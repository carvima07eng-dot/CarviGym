package com.carvigym.api.coach.service;

import com.carvigym.api.coach.dto.CoachActionCardDTO;
import com.carvigym.api.program.dto.ProgramDayDTO;
import com.carvigym.api.program.dto.TrainingProgramDTO;
import com.carvigym.api.program.service.ProgramService;
import com.carvigym.api.stats.dto.*;
import com.carvigym.api.stats.service.RecoveryService;
import com.carvigym.api.stats.service.StatsService;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.wellness.dto.BodyMeasurementOverviewDTO;
import com.carvigym.api.wellness.dto.DailyWellnessDTO;
import com.carvigym.api.wellness.service.BodyMeasurementService;
import com.carvigym.api.wellness.service.WellnessService;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

import java.util.*;
import java.util.stream.Collectors;

/**
 * Zero-config & offline intelligent Spanish Personal Trainer engine.
 * Used seamlessly whenever Groq is unconfigured, rate-limited, or unavailable,
 * synthesizing 100% real athlete telemetry (mesocycle, recovery, Big-6, macros, measurements)
 * plus actionable structured cards.
 */
@Component
@RequiredArgsConstructor
public class LocalAthleteCoach {

    public static final String SOURCE = "LOCAL_ATHLETE_ENGINE";

    public record LocalCoachReply(String content, List<CoachActionCardDTO> actions) {}

    private final ProgramService programService;
    private final RecoveryService recoveryService;
    private final StatsService statsService;
    private final WellnessService wellnessService;
    private final BodyMeasurementService bodyMeasurementService;

    public LocalCoachReply answer(User user, String question) {
        Long userId = user.getId();
        String norm = SpotterLocalCoach.normalize(question);
        String athleteName = user.getDisplayName() != null && !user.getDisplayName().isBlank()
                ? user.getDisplayName().trim() : user.getUsername();

        // 1. Safety / active pain check FIRST
        if (SpotterLocalCoach.hasPainSignal(question)) {
            return new LocalCoachReply(
                    "**Prioridad absoluta: tu seguridad.** Si notas dolor agudo, pinchazo o mareo, detén el ejercicio de inmediato y no fuerces el rango.\n"
                            + "- Descarga el peso y evita los movimientos que reproduzcan la molestia.\n"
                            + "- Si persiste más de 24-48 h, consulta con un fisioterapeuta o médico deportivo.\n"
                            + "- Cuando vuelvas, podemos reducir volumen con tu **Escudo de Descarga** y revisar tu técnica con el Spotter IA.",
                    List.of(CoachActionCardDTO.builder()
                            .type("OPEN_RECOVERY")
                            .title("Revisar mapa de recuperación y descarga")
                            .description("Comprueba fatiga muscular y activa una semana de descarga si lo necesitas.")
                            .route("/recovery")
                            .payload(Map.of("recommendedAction", "DELOAD_CHECK"))
                            .build())
            );
        }

        Optional<TrainingProgramDTO> activeProgram = programService.getActiveProgram(user);
        RecoveryDTO recovery = recoveryService.getRecovery(userId);
        Optional<DailyWellnessDTO> todayWellness = wellnessService.findTodaySummary(userId);
        StrengthStandardsDTO standards = statsService.getStrengthStandards(userId);
        List<PersonalRecordDTO> prs = statsService.getPersonalRecords(userId);
        BodyMeasurementOverviewDTO measurements = bodyMeasurementService.getOverview(user);

        List<CoachActionCardDTO> actions = new ArrayList<>();

        // 2. Nutrition / macros / water / TDEE intent
        if (containsAny(norm, "dieta", "nutricion", "caloria", "kcal", "macro", "proteina", "carbo", "grasa", "agua", "comer", "comida", "tdee", "peso corporal")) {
            return buildNutritionReply(athleteName, todayWellness, measurements);
        }

        // 3. Big-6 / strength standards / PR / progression intent
        if (containsAny(norm, "fuerza", "1rm", "pr", "record", "big 6", "big6", "dots", "estandar", "subir peso", "progres", "sobrecarga", "sentadilla", "banca", "peso muerto")) {
            return buildStrengthAndOverloadReply(athleteName, standards, prs, activeProgram);
        }

        // 4. Recovery / fatigue / deload / symmetry intent
        if (containsAny(norm, "recupera", "fatiga", "descarga", "deload", "cansad", "sueno", "dorm", "readiness", "simetr", "medicion", "cintura")) {
            return buildRecoveryAndBodyReply(athleteName, recovery, todayWellness, measurements);
        }

        // 5. Mesocycle / planning / routine intent
        if (containsAny(norm, "mesociclo", "programa", "plan", "rutina", "semana", "split")) {
            return buildMesocycleReply(athleteName, activeProgram, recovery);
        }

        // 6. Default holistic briefing: today's session + recovery + nutrition + overload cue
        StringBuilder sb = new StringBuilder();
        sb.append("¡Buenas, **").append(athleteName).append("**! Aquí tienes tu lectura real de hoy:\n");

        if (activeProgram.isPresent()) {
            TrainingProgramDTO prog = activeProgram.get();
            ProgramDayDTO next = CoachContextBuilder.findNextIncompleteDay(prog);
            if (next != null) {
                sb.append("- **Mesociclo activo:** ").append(prog.getName())
                        .append(" (sem ").append(prog.getCurrentWeek()).append('/').append(prog.getDurationWeeks())
                        .append("). Toca **").append(next.getTitle()).append("** a **RPE ")
                        .append(next.getIntensityRpeTarget() != null ? next.getIntensityRpeTarget() : 8.0).append("**.\n");
                actions.add(CoachActionCardDTO.builder()
                        .type("START_MESOCYCLE_DAY")
                        .title("Iniciar " + next.getTitle())
                        .description("Semana " + next.getWeekNumber() + " · RPE " + next.getIntensityRpeTarget())
                        .route(next.getRoutineId() != null ? "/workouts/new?routineId=" + next.getRoutineId() : "/programs")
                        .payload(Map.of("programId", prog.getId(), "dayId", next.getId()))
                        .build());
            }
        } else if (recovery.getSuggestion() != null) {
            sb.append("- **Entreno sugerido hoy:** **").append(recovery.getSuggestion().getTitle())
                    .append("** (").append(recovery.getSuggestion().getReason()).append(").\n");
            actions.add(CoachActionCardDTO.builder()
                    .type("GENERATE_MESOCYCLE")
                    .title("Crear mesociclo periodizado")
                    .description("Genera un plan progresivo de 6 semanas con descarga automática.")
                    .route("/programs")
                    .payload(Map.of("endpoint", "/api/coach/mesocycle"))
                    .build());
        }

        List<MuscleRecoveryDTO> tired = recovery.getMuscles().stream().filter(m -> m.getRecovery() < 85).toList();
        if (tired.isEmpty()) {
            sb.append("- **Recuperación:** Todos los grupos musculares están frescos al **100 %** para buscar sobrecarga (+2,5 kg o +1 rep en tu básico).\n");
        } else {
            String tiredList = tired.stream().limit(3)
                    .map(m -> CoachContextBuilder.MUSCLES.getOrDefault(m.getMuscleGroup(), m.getMuscleGroup()) + " (" + m.getRecovery() + "%)")
                    .collect(Collectors.joining(", "));
            sb.append("- **Recuperación:** Músculos aún cargados: **").append(tiredList)
                    .append("**; prioriza los grupos frescos hoy.\n");
        }

        if (standards != null && standards.getPowerTotalKg() > 0) {
            sb.append("- **Estándares Big-6:** Nivel **").append(standards.getOverallTier())
                    .append("** · Total SBD **").append(CoachContextBuilder.kg(standards.getPowerTotalKg()))
                    .append(" kg** (DOTS ").append(String.format(Locale.US, "%.1f", standards.getDotsScore())).append(").\n");
        }

        todayWellness.ifPresentOrElse(w -> {
            int remProt = Math.max(0, (w.getProteinTargetG() != null ? w.getProteinTargetG() : 150)
                    - (w.getProteinG() != null ? w.getProteinG() : 0));
            int remWater = Math.max(0, (w.getWaterTargetMl() != null ? w.getWaterTargetMl() : 2800)
                    - (w.getWaterMl() != null ? w.getWaterMl() : 0));
            sb.append("- **Bienestar hoy:** Te faltan **").append(remProt).append(" g de proteína** y **")
                    .append(remWater).append(" ml de agua**")
                    .append(Boolean.TRUE.equals(w.getWellbeingCheckInLogged())
                            ? " (Readiness **" + w.getReadinessScore() + "/100**)." : ".")
                    .append('\n');
        }, () -> {
            sb.append("- **Bienestar hoy:** Aún sin registrar. Anota sueño y agua para desbloquear tu Readiness y +35 XP.\n");
            actions.add(CoachActionCardDTO.builder()
                    .type("LOG_WELLNESS")
                    .title("Registrar check-in de bienestar")
                    .description("Calcula tu Readiness de hoy y ajusta la intensidad.")
                    .route("/wellness")
                    .payload(Map.of("endpoint", "/api/wellness/metrics"))
                    .build());
        });

        if (measurements != null && measurements.getLatest() != null && measurements.getLatest().getWeightKg() != null) {
            sb.append("- **Composición corporal:** Último peso **")
                    .append(CoachContextBuilder.kg(measurements.getLatest().getWeightKg())).append(" kg**");
            if (measurements.getBicepSymmetryPct() != null) {
                sb.append(" · Simetría bíceps **").append(measurements.getBicepSymmetryPct()).append("%**");
            }
            sb.append(".\n");
        }

        return new LocalCoachReply(sb.toString().trim(), actions);
    }

    public List<CoachActionCardDTO> inferContextualActions(User user, String question) {
        List<CoachActionCardDTO> actions = new ArrayList<>();
        String norm = SpotterLocalCoach.normalize(question);
        programService.getActiveProgram(user).ifPresentOrElse(prog -> {
            ProgramDayDTO next = CoachContextBuilder.findNextIncompleteDay(prog);
            if (next != null) {
                actions.add(CoachActionCardDTO.builder()
                        .type("START_MESOCYCLE_DAY")
                        .title("Siguiente sesión: " + next.getTitle())
                        .description("Semana " + next.getWeekNumber() + " · RPE " + next.getIntensityRpeTarget())
                        .route(next.getRoutineId() != null ? "/workouts/new?routineId=" + next.getRoutineId() : "/programs")
                        .payload(Map.of("programId", prog.getId(), "dayId", next.getId()))
                        .build());
            }
        }, () -> {
            if (containsAny(norm, "mesociclo", "programa", "plan", "rutina", "entreno", "hoy")) {
                actions.add(CoachActionCardDTO.builder()
                        .type("GENERATE_MESOCYCLE")
                        .title("Generar mesociclo personalizado")
                        .description("Crea tu plan periodizado de 4-12 semanas en 1 toque.")
                        .route("/programs")
                        .payload(Map.of("endpoint", "/api/coach/mesocycle"))
                        .build());
            }
        });
        if (containsAny(norm, "dieta", "macro", "proteina", "agua", "caloria", "tdee")) {
            actions.add(CoachActionCardDTO.builder()
                    .type("OPEN_TDEE")
                    .title("Calcular TDEE y macros")
                    .description("Ajusta tus calorías exactas con Mifflin-St Jeor.")
                    .route("/wellness")
                    .payload(Map.of("endpoint", "/api/wellness/tdee-calculator"))
                    .build());
        }
        return actions;
    }

    private LocalCoachReply buildNutritionReply(String name, Optional<DailyWellnessDTO> todayOpt,
                                                BodyMeasurementOverviewDTO measurements) {
        StringBuilder sb = new StringBuilder();
        sb.append("Plan nutricional de hoy para **").append(name).append("**:\n");
        if (todayOpt.isPresent()) {
            DailyWellnessDTO w = todayOpt.get();
            int calTarget = w.getCaloriesTarget() != null ? w.getCaloriesTarget() : 2300;
            int calConsumed = w.getCaloriesConsumed() != null ? w.getCaloriesConsumed() : 0;
            int protTarget = w.getProteinTargetG() != null ? w.getProteinTargetG() : 150;
            int protConsumed = w.getProteinG() != null ? w.getProteinG() : 0;
            int carbsTarget = w.getCarbsTargetG() != null ? w.getCarbsTargetG() : 240;
            int carbsConsumed = w.getCarbsG() != null ? w.getCarbsG() : 0;
            int waterTarget = w.getWaterTargetMl() != null ? w.getWaterTargetMl() : 2800;
            int waterConsumed = w.getWaterMl() != null ? w.getWaterMl() : 0;
            int remKcal = Math.max(0, calTarget - calConsumed);
            int remProt = Math.max(0, protTarget - protConsumed);
            int remCarbs = Math.max(0, carbsTarget - carbsConsumed);
            int remWater = Math.max(0, waterTarget - waterConsumed);
            sb.append("- **Calorías:** ").append(calConsumed).append('/').append(calTarget)
                    .append(" kcal (te quedan **").append(remKcal).append(" kcal**).\n");
            sb.append("- **Macros restantes:** **").append(remProt).append(" g proteína**, **")
                    .append(remCarbs).append(" g carbohidratos**.\n");
            sb.append("- **Hidratación:** ").append(waterConsumed).append('/').append(waterTarget)
                    .append(" ml (añade **").append(remWater).append(" ml**).\n");
        } else {
            sb.append("- Todavía no has registrado comidas ni agua hoy. Empieza con una plantilla rápida rica en proteína (30-45 g por toma).\n");
        }
        if (measurements != null && measurements.getLatest() != null && measurements.getLatest().getWeightKg() != null) {
            sb.append("- **Peso registrado:** **").append(CoachContextBuilder.kg(measurements.getLatest().getWeightKg()))
                    .append(" kg** — puedes recalibrar tus objetivos con la calculadora **Mifflin-St Jeor**.\n");
        }
        return new LocalCoachReply(sb.toString().trim(), List.of(
                CoachActionCardDTO.builder()
                        .type("OPEN_TDEE")
                        .title("Calculadora TDEE Mifflin-St Jeor")
                        .description("Calcula y guarda tus macros personalizados.")
                        .route("/wellness")
                        .payload(Map.of("endpoint", "/api/wellness/tdee-calculator"))
                        .build(),
                CoachActionCardDTO.builder()
                        .type("LOG_MEAL_PRESET")
                        .title("Registrar comida en 1 toque")
                        .description("Usa tus plantillas altas en proteína.")
                        .route("/wellness")
                        .payload(Map.of("endpoint", "/api/wellness/meal-presets"))
                        .build()
        ));
    }

    private LocalCoachReply buildStrengthAndOverloadReply(String name, StrengthStandardsDTO standards,
                                                          List<PersonalRecordDTO> prs,
                                                          Optional<TrainingProgramDTO> activeProgram) {
        StringBuilder sb = new StringBuilder();
        sb.append("Análisis de fuerza y progresión para **").append(name).append("**:\n");
        if (standards != null) {
            sb.append("- **Big-6 & DOTS:** Nivel **").append(standards.getOverallTier())
                    .append("** (").append(standards.getOverallScore()).append("/100), Total SBD **")
                    .append(CoachContextBuilder.kg(standards.getPowerTotalKg())).append(" kg**, DOTS **")
                    .append(String.format(Locale.US, "%.1f", standards.getDotsScore())).append("**.\n");
            standards.getLifts().stream()
                    .filter(l -> l.getBest1RmKg() > 0 && l.getNextTierName() != null && l.getKgToNextTier() > 0)
                    .limit(3)
                    .forEach(l -> sb.append("- **").append(l.getLiftName()).append(":** 1RM **")
                            .append(CoachContextBuilder.kg(l.getBest1RmKg())).append(" kg** → objetivo **")
                            .append(l.getNextTierName()).append("** (+**")
                            .append(CoachContextBuilder.kg(l.getKgToNextTier())).append(" kg**).\n"));
        }
        if (!prs.isEmpty()) {
            PersonalRecordDTO top = prs.get(0);
            sb.append("- **Sobrecarga recomendada:** En **").append(top.getExerciseName())
                    .append("**, busca **+2,5 kg** o **+1 repetición** sobre tus ")
                    .append(CoachContextBuilder.kg(top.getMaxWeight())).append(" kg manteniendo RIR 1-2.\n");
        } else {
            sb.append("- Registra tus primeras series efectivas en los básicos (Sentadilla, Press Banca, Peso Muerto) para calcular tus objetivos Big-6.\n");
        }
        activeProgram.ifPresent(p -> sb.append("- **Mesociclo:** Semana ")
                .append(p.getCurrentWeek()).append('/').append(p.getDurationWeeks()).append(" activa.\n"));

        return new LocalCoachReply(sb.toString().trim(), List.of(
                CoachActionCardDTO.builder()
                        .type("VIEW_STRENGTH_STANDARDS")
                        .title("Ver estándares Big-6 y DOTS")
                        .description("Consulta tus ratios por peso corporal y próximos objetivos.")
                        .route("/stats")
                        .payload(Map.of("endpoint", "/api/stats/strength-standards"))
                        .build()
        ));
    }

    private LocalCoachReply buildRecoveryAndBodyReply(String name, RecoveryDTO recovery,
                                                      Optional<DailyWellnessDTO> todayOpt,
                                                      BodyMeasurementOverviewDTO measurements) {
        StringBuilder sb = new StringBuilder();
        sb.append("Estado de recuperación y biomecánica para **").append(name).append("**:\n");
        List<MuscleRecoveryDTO> tired = recovery.getMuscles().stream().filter(m -> m.getRecovery() < 85).toList();
        if (tired.isEmpty()) {
            sb.append("- **Músculos:** Todos recuperados al **100 %**.\n");
        } else {
            sb.append("- **Músculos en recuperación:** ")
                    .append(tired.stream().limit(4)
                            .map(m -> "**" + CoachContextBuilder.MUSCLES.getOrDefault(m.getMuscleGroup(), m.getMuscleGroup())
                                    + "** " + m.getRecovery() + "% (" + m.getHoursUntilFresh() + "h)")
                            .collect(Collectors.joining(", ")))
                    .append(".\n");
        }
        if (recovery.getBiomechanics() != null) {
            BiomechanicsDTO bio = recovery.getBiomechanics();
            sb.append("- **Equilibrio 14d:** **").append(bio.getBalanceScore()).append("/100**")
                    .append(" · Ratio empuje/tirón **").append(bio.getPushPullRatio()).append("**")
                    .append(bio.isDeloadRecommended() ? " · **Descarga recomendada esta semana.**" : ".")
                    .append('\n');
        }
        todayOpt.filter(w -> Boolean.TRUE.equals(w.getWellbeingCheckInLogged()))
                .ifPresent(w -> sb.append("- **Readiness hoy:** **").append(w.getReadinessScore())
                        .append("/100** (").append(w.getReadinessLabel()).append(").\n"));
        if (measurements != null && measurements.getLatest() != null) {
            sb.append("- **Mediciones:** ");
            List<String> mParts = new ArrayList<>();
            if (measurements.getLatest().getWeightKg() != null)
                mParts.add("peso " + CoachContextBuilder.kg(measurements.getLatest().getWeightKg()) + " kg");
            if (measurements.getBicepSymmetryPct() != null)
                mParts.add("simetría bíceps " + measurements.getBicepSymmetryPct() + "%");
            if (measurements.getThighSymmetryPct() != null)
                mParts.add("simetría muslos " + measurements.getThighSymmetryPct() + "%");
            sb.append(mParts.isEmpty() ? "registradas el " + measurements.getLatest().getMeasuredOn() : String.join(", ", mParts))
                    .append(".\n");
        }
        return new LocalCoachReply(sb.toString().trim(), List.of(
                CoachActionCardDTO.builder()
                        .type("OPEN_RECOVERY")
                        .title("Abrir mapa de recuperación 3D")
                        .description("Consulta horas restantes de recuperación por músculo.")
                        .route("/recovery")
                        .payload(Map.of("endpoint", "/api/stats/recovery"))
                        .build()
        ));
    }

    private LocalCoachReply buildMesocycleReply(String name, Optional<TrainingProgramDTO> activeProgram, RecoveryDTO recovery) {
        if (activeProgram.isPresent()) {
            TrainingProgramDTO prog = activeProgram.get();
            ProgramDayDTO next = CoachContextBuilder.findNextIncompleteDay(prog);
            StringBuilder sb = new StringBuilder();
            sb.append("Tu mesociclo actual, **").append(name).append("**:\n");
            sb.append("- **").append(prog.getName()).append("** · Semana **")
                    .append(prog.getCurrentWeek()).append('/').append(prog.getDurationWeeks())
                    .append("** (").append(Math.round(prog.getAdherencePct())).append("% completado).\n");
            if (next != null) {
                sb.append("- **Próxima sesión:** ").append(next.getTitle())
                        .append(" · RPE objetivo **").append(next.getIntensityRpeTarget()).append("**.\n");
            }
            return new LocalCoachReply(sb.toString().trim(), List.of(
                    CoachActionCardDTO.builder()
                            .type("START_MESOCYCLE_DAY")
                            .title(next != null ? "Empezar " + next.getTitle() : "Ver mesociclo")
                            .description("Progresión RPE y descarga periodizada.")
                            .route("/programs")
                            .payload(Map.of("programId", prog.getId()))
                            .build()
            ));
        }
        String suggestion = recovery.getSuggestion() != null ? recovery.getSuggestion().getTitle() : "Upper / Lower";
        return new LocalCoachReply(
                "**" + name + "**, todavía no tienes un mesociclo periodizado activo.\n"
                        + "- Puedo generarte ahora mismo un bloque de **6 semanas** con progresión automática de RPE (7.0 → 9.0) y descarga en la semana final.\n"
                        + "- Mientras tanto, para hoy te encaja genial: **" + suggestion + "**.",
                List.of(CoachActionCardDTO.builder()
                        .type("GENERATE_MESOCYCLE")
                        .title("Generar mesociclo de 6 semanas")
                        .description("Plan completo con rutinas enlazadas y descarga.")
                        .route("/programs")
                        .payload(Map.of("endpoint", "/api/coach/mesocycle", "durationWeeks", 6, "daysPerWeek", 4))
                        .build())
        );
    }

    private static boolean containsAny(String text, String... keywords) {
        for (String kw : keywords) {
            if (text.contains(kw)) return true;
        }
        return false;
    }
}
