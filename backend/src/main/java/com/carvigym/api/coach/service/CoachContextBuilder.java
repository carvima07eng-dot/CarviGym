package com.carvigym.api.coach.service;

import com.carvigym.api.gamification.dto.StreakDTO;
import com.carvigym.api.gamification.service.StreakService;
import com.carvigym.api.organization.entity.GymClassBooking;
import com.carvigym.api.organization.entity.OrganizationMember;
import com.carvigym.api.organization.repository.GymClassBookingRepository;
import com.carvigym.api.organization.repository.OrganizationMemberRepository;
import com.carvigym.api.program.dto.ProgramDayDTO;
import com.carvigym.api.program.dto.TrainingProgramDTO;
import com.carvigym.api.program.service.ProgramService;
import com.carvigym.api.progress.dto.ProgressDTO;
import com.carvigym.api.progress.service.ProgressService;
import com.carvigym.api.ranking.dto.UserRankDTO;
import com.carvigym.api.ranking.service.RankingService;
import com.carvigym.api.routine.entity.Routine;
import com.carvigym.api.routine.repository.RoutineRepository;
import com.carvigym.api.stats.dto.*;
import com.carvigym.api.stats.service.RecoveryService;
import com.carvigym.api.stats.service.StatsService;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.wellness.dto.BodyMeasurementDTO;
import com.carvigym.api.wellness.dto.BodyMeasurementOverviewDTO;
import com.carvigym.api.wellness.entity.DailyWellnessLog;
import com.carvigym.api.wellness.repository.DailyWellnessLogRepository;
import com.carvigym.api.wellness.service.BodyMeasurementService;
import com.carvigym.api.wellness.service.WellnessService;
import com.carvigym.api.workout.entity.Workout;
import com.carvigym.api.workout.entity.WorkoutSet;
import com.carvigym.api.workout.repository.WorkoutRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Component;
import org.springframework.transaction.support.TransactionTemplate;

import java.time.DayOfWeek;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.time.format.TextStyle;
import java.time.temporal.TemporalAdjusters;
import java.util.*;
import java.util.concurrent.ConcurrentHashMap;
import java.util.stream.Collectors;

/**
 * Builds a sandboxed (<athlete_context>...</athlete_context>) plain-Spanish telemetry dossier
 * for the AI Coach and compact cached summaries for real-time Spotter voice feedback.
 */
@Component
@RequiredArgsConstructor
public class CoachContextBuilder {

    private static final Locale ES = Locale.forLanguageTag("es-ES");
    private static final long SPOTTER_CACHE_TTL_SECONDS = 45;
    private static final int SPOTTER_CACHE_MAX_SIZE = 500;

    static final Map<String, String> MUSCLES = Map.ofEntries(
            Map.entry("CHEST", "pecho"), Map.entry("BACK", "espalda"), Map.entry("SHOULDERS", "hombros"),
            Map.entry("BICEPS", "bíceps"), Map.entry("TRICEPS", "tríceps"), Map.entry("FOREARMS", "antebrazos"),
            Map.entry("QUADRICEPS", "cuádriceps"), Map.entry("HAMSTRINGS", "isquios"), Map.entry("GLUTES", "glúteos"),
            Map.entry("CALVES", "gemelos"), Map.entry("ABS", "abdomen"), Map.entry("CORE", "core"),
            Map.entry("TRAPS", "trapecio"), Map.entry("LATS", "dorsales"));

    private static final Map<String, String> GOALS = Map.of(
            "STRENGTH", "ganar fuerza", "HYPERTROPHY", "ganar músculo", "FAT_LOSS", "perder grasa",
            "ENDURANCE", "mejorar la resistencia", "GENERAL", "estar en forma");

    private static final Map<String, String> LEVELS = Map.of(
            "BEGINNER", "principiante", "INTERMEDIATE", "intermedio", "ADVANCED", "avanzado");

    private static final Map<String, String> LEAGUES = Map.of(
            "BRONZE", "Bronce", "SILVER", "Plata", "GOLD", "Oro", "SAPPHIRE", "Zafiro",
            "RUBY", "Rubí", "EMERALD", "Esmeralda", "DIAMOND", "Diamante");

    private static final Map<String, String> TIERS = Map.of(
            "BRONZE", "Bronce", "SILVER", "Plata", "GOLD", "Oro", "PLATINUM", "Platino",
            "DIAMOND", "Diamante", "ELITE", "Élite");

    private record CachedSpotterContext(String text, Instant expiresAt) {}

    private final Map<String, CachedSpotterContext> spotterContextCache = new ConcurrentHashMap<>();

    private final ProgressService progressService;
    private final StreakService streakService;
    private final StatsService statsService;
    private final RankingService rankingService;
    private final RecoveryService recoveryService;
    private final WellnessService wellnessService;
    private final ProgramService programService;
    private final BodyMeasurementService bodyMeasurementService;
    private final DailyWellnessLogRepository dailyWellnessLogRepository;
    private final WorkoutRepository workoutRepository;
    private final OrganizationMemberRepository organizationMemberRepository;
    private final GymClassBookingRepository gymClassBookingRepository;
    private final RoutineRepository routineRepository;
    private final TransactionTemplate transactionTemplate;

    public void evictCache(Long userId) {
        if (userId == null) return;
        String prefix = userId + ":";
        spotterContextCache.keySet().removeIf(k -> k.startsWith(prefix));
    }

    public String build(User user) {
        Long userId = user.getId();
        LocalDate today = LocalDate.now();
        LocalDate weekStart = today.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY));
        long thisWeek = workoutRepository.countFinishedBetween(userId,
                weekStart.atStartOfDay(), weekStart.plusWeeks(1).atStartOfDay());
        ProgressDTO progress = progressService.getProgress(userId);
        StreakDTO streak = streakService.getStreak(userId);

        StringBuilder sb = new StringBuilder();
        sb.append("<athlete_context>\n");
        sb.append("DATOS DEL ATLETA (hoy es ")
                .append(today.getDayOfWeek().getDisplayName(TextStyle.FULL, ES)).append(' ')
                .append(today.format(DateTimeFormatter.ofPattern("d/M/yyyy"))).append("):\n");
        sb.append("- Nombre: ").append(clampXml(user.getDisplayName() != null ? user.getDisplayName() : user.getUsername(), 50))
                .append(". Objetivo: ").append(GOALS.getOrDefault(String.valueOf(user.getFitnessGoal()), "no indicado"))
                .append(". Experiencia: ").append(LEVELS.getOrDefault(String.valueOf(user.getExperienceLevel()), "no indicada"))
                .append(".\n");
        sb.append("- Objetivo semanal: ").append(user.getWeeklyGoal()).append(" entrenos; lleva ")
                .append(thisWeek).append(" esta semana.\n");
        sb.append("- Nivel CarviGym ").append(progress.getLevel().getLevel())
                .append(" (").append(progress.getLevel().getTotalXp()).append(" XP), liga ")
                .append(LEAGUES.getOrDefault(progress.getLeague(), progress.getLeague()));
        if (progress.getLeaguePosition() > 0) {
            sb.append(", puesto ").append(progress.getLeaguePosition()).append(" de ").append(progress.getLeagueSize());
        }
        sb.append(". Racha actual: ").append(streak.getCurrentStreak()).append(" días (mejor: ")
                .append(streak.getLongestStreak()).append(").\n");

        // Active Mesocycle & Next Day
        programService.getActiveProgram(user).ifPresent(prog -> appendActiveProgramContext(sb, prog));

        // Recent Workouts (working sets only, @ RPE X, tie-break by e1RM)
        String recent = transactionTemplate.execute(status -> recentWorkouts(userId));
        sb.append("\nÚLTIMOS ENTRENOS:\n").append(recent == null || recent.isEmpty() ? "- Todavía no ha registrado ninguno.\n" : recent);

        // Personal Records with verified/form score
        List<PersonalRecordDTO> records = statsService.getPersonalRecords(userId);
        if (!records.isEmpty()) {
            sb.append("\nRÉCORDS PERSONALES (1RM estimado):\n");
            for (PersonalRecordDTO r : records.stream().limit(8).toList()) {
                sb.append("- ").append(clampXml(r.getExerciseName(), 80)).append(": ").append(kg(r.getBest1RM()))
                        .append(" kg (mejor serie: ").append(kg(r.getMaxWeight())).append(" kg × ")
                        .append(r.getMaxReps() != null ? r.getMaxReps() : 1);
                if (r.getBestFormScore() != null) {
                    sb.append(", técnica ").append(r.getBestFormScore()).append("/100");
                }
                if (Boolean.TRUE.equals(r.getVerified())) {
                    sb.append(", verificado Spotter IA");
                }
                sb.append(")\n");
            }
        }

        // Big-6 Strength Standards & DOTS
        StrengthStandardsDTO standards = statsService.getStrengthStandards(userId);
        if (standards != null) {
            appendStrengthStandardsContext(sb, standards);
        }

        // Body Measurements & L/R Symmetry
        BodyMeasurementOverviewDTO measurements = bodyMeasurementService.getOverview(user);
        if (measurements != null && measurements.getLatest() != null) {
            appendBodyMeasurementContext(sb, measurements);
        }

        List<UserRankDTO> ranks = rankingService.getMyRanks(userId);
        if (!ranks.isEmpty()) {
            sb.append("\nRANGOS POR MÚSCULO: ").append(ranks.stream()
                    .map(r -> MUSCLES.getOrDefault(r.getMuscleGroup(), r.getMuscleGroup()) + " " + rankLabel(r.getCurrentRank()))
                    .collect(Collectors.joining(", "))).append(".\n");
        }

        RecoveryDTO recovery = recoveryService.getRecovery(userId);
        List<MuscleRecoveryDTO> tired = recovery.getMuscles().stream().filter(m -> m.getRecovery() < 85).toList();
        sb.append("\nRECUPERACIÓN AHORA: ");
        if (tired.isEmpty()) {
            sb.append("todos los músculos al 100 %.\n");
        } else {
            sb.append(tired.stream()
                    .map(m -> MUSCLES.getOrDefault(m.getMuscleGroup(), m.getMuscleGroup()) + " al " + m.getRecovery()
                            + " % (listo en " + m.getHoursUntilFresh() + " h)")
                    .collect(Collectors.joining(", "))).append("; el resto, recuperado.\n");
        }
        if (recovery.getSuggestion() != null) {
            sb.append("Entreno que sugiere la app para hoy: ").append(clampXml(recovery.getSuggestion().getTitle(), 100))
                    .append(" (").append(clampXml(recovery.getSuggestion().getReason(), 220)).append(")\n");
        }

        // Biomechanics & Deload Shield context
        BiomechanicsDTO bio = recovery.getBiomechanics();
        if (bio != null) {
            sb.append("\nBIOMECÁNICA Y DESCARGA (14d): equilibrio ").append(bio.getBalanceScore())
                    .append("/100, ratio empuje/tirón ").append(bio.getPushPullRatio())
                    .append(", superior/inferior ").append(bio.getUpperLowerRatio())
                    .append(", series últimos 7d: ").append(bio.getSetsLast7Days()).append('.');
            if (bio.isDeloadShieldActive()) {
                sb.append(" Escudo de Descarga ACTIVO hasta ").append(bio.getDeloadShieldUntil()).append('.');
            } else if (bio.isDeloadRecommended()) {
                sb.append(" Se recomienda semana de descarga por fatiga acumulada.");
            }
            if (bio.getAlerts() != null && !bio.getAlerts().isEmpty()) {
                sb.append(" Alertas: ").append(bio.getAlerts().stream()
                        .map(a -> clampXml(a, 140))
                        .collect(Collectors.joining(" | ")));
            }
            sb.append('\n');
        }

        // Full Wellness context (full macros + readinessLabel) & 7-day rolling averages
        appendWellnessAndRolling7dContext(sb, userId, today);

        // Personal routines + active club context
        String routinesAndClub = transactionTemplate.execute(status -> buildRoutinesAndClubContext(userId));
        if (routinesAndClub != null && !routinesAndClub.isBlank()) {
            sb.append(routinesAndClub);
        }

        sb.append("</athlete_context>");
        return sb.toString();
    }

    /** Compact cached athlete summary (<150 tokens) for ultra-fast live Spotter voice replies. */
    public String buildCompactSpotterContext(User user) {
        return buildCompactSpotterContext(user, null, null);
    }

    /**
     * Enriched compact Spotter context (45s per-user/exercise cache) adding exact PR for the
     * current exercise, recovery % of the primary muscle, and active mesocycle RPE target.
     */
    public String buildCompactSpotterContext(User user, String exerciseName, String profile) {
        Long userId = user.getId();
        String normEx = exerciseName != null ? sanitizeXmlData(exerciseName).toLowerCase(Locale.ROOT) : "";
        String normProf = profile != null ? sanitizeXmlData(profile).toLowerCase(Locale.ROOT) : "";
        String cacheKey = userId + ":" + normEx + ":" + normProf;
        Instant now = Instant.now();
        CachedSpotterContext cached = spotterContextCache.get(cacheKey);
        if (cached != null && cached.expiresAt().isAfter(now)) {
            return cached.text();
        }

        StringBuilder sb = new StringBuilder();
        sb.append("PERFIL ATLETA: ")
                .append(clampXml(user.getDisplayName() != null ? user.getDisplayName() : user.getUsername(), 50))
                .append(" · Objetivo: ").append(GOALS.getOrDefault(String.valueOf(user.getFitnessGoal()), "general"))
                .append(" · Nivel: ").append(LEVELS.getOrDefault(String.valueOf(user.getExperienceLevel()), "intermedio"));
        if (user.getDeloadShieldUntil() != null && !LocalDate.now().isAfter(user.getDeloadShieldUntil())) {
            sb.append(" · EN SEMANA DE DESCARGA");
        }
        wellnessService.findTodaySummary(userId).ifPresent(w -> {
            if (Boolean.TRUE.equals(w.getWellbeingCheckInLogged())) {
                sb.append(" · Readiness hoy: ").append(w.getReadinessScore()).append("/100");
            }
        });

        List<PersonalRecordDTO> prs = statsService.getPersonalRecords(userId);
        if (!prs.isEmpty()) {
            String normTarget = CoachService.normalize(normEx);
            Optional<PersonalRecordDTO> matchingPr = normTarget.isEmpty() ? Optional.empty() : prs.stream()
                    .filter(r -> {
                        if (r.getExerciseName() == null) return false;
                        String cand = CoachService.normalize(r.getExerciseName());
                        return !cand.isEmpty() && (cand.contains(normTarget) || normTarget.contains(cand));
                    })
                    .findFirst();
            if (matchingPr.isPresent()) {
                PersonalRecordDTO pr = matchingPr.get();
                sb.append(" · PR en ").append(clampXml(pr.getExerciseName(), 60))
                        .append(": 1RM ").append(kg(pr.getBest1RM())).append("kg (mejor ")
                        .append(kg(pr.getMaxWeight())).append("kg × ").append(pr.getMaxReps()).append(')');
            } else {
                sb.append(" · Top PRs: ").append(prs.stream().limit(3)
                        .map(r -> clampXml(r.getExerciseName(), 40) + " " + kg(r.getMaxWeight()) + "kg")
                        .collect(Collectors.joining(", ")));
            }
        }

        // Primary muscle recovery for this exercise profile
        String primaryMuscle = primaryMuscleForProfile(normProf);
        if (primaryMuscle != null) {
            RecoveryDTO recovery = recoveryService.getRecovery(userId);
            recovery.getMuscles().stream()
                    .filter(m -> primaryMuscle.equalsIgnoreCase(m.getMuscleGroup()))
                    .findFirst()
                    .ifPresent(m -> sb.append(" · Recuperación ")
                            .append(MUSCLES.getOrDefault(m.getMuscleGroup(), m.getMuscleGroup()))
                            .append(": ").append(m.getRecovery()).append('%'));
        }

        // Active mesocycle RPE target
        programService.getActiveProgram(user).ifPresent(prog -> {
            ProgramDayDTO nextDay = findNextIncompleteDay(prog);
            if (nextDay != null && nextDay.getIntensityRpeTarget() != null) {
                sb.append(" · Mesociclo sem ").append(prog.getCurrentWeek()).append('/').append(prog.getDurationWeeks())
                        .append(" RPE objetivo ").append(nextDay.getIntensityRpeTarget());
                if (nextDay.isDeload()) {
                    sb.append(" (descarga)");
                }
            }
        });

        String text = sb.toString();
        if (spotterContextCache.size() >= SPOTTER_CACHE_MAX_SIZE) {
            spotterContextCache.entrySet().removeIf(e -> e.getValue().expiresAt().isBefore(now));
            if (spotterContextCache.size() >= SPOTTER_CACHE_MAX_SIZE) {
                spotterContextCache.clear();
            }
        }
        spotterContextCache.put(cacheKey, new CachedSpotterContext(text, now.plusSeconds(SPOTTER_CACHE_TTL_SECONDS)));
        return text;
    }

    private static void appendActiveProgramContext(StringBuilder sb, TrainingProgramDTO prog) {
        sb.append("\nMESOCICLO ACTIVO:\n- ").append(clampXml(prog.getName(), 120))
                .append(" (").append(prog.getGoal() != null ? prog.getGoal().name() : "GENERAL")
                .append(", semana ").append(prog.getCurrentWeek()).append('/').append(prog.getDurationWeeks())
                .append(", adherencia ").append(prog.getCompletedDays()).append('/').append(prog.getTotalDays())
                .append(" sesiones · ").append(Math.round(prog.getAdherencePct())).append("%)");
        if (prog.getDeloadWeek() != null && prog.getDeloadWeek().equals(prog.getCurrentWeek())) {
            sb.append(" [SEMANA DE DESCARGA ACTIVA]");
        }
        sb.append('\n');
        ProgramDayDTO next = findNextIncompleteDay(prog);
        if (next != null) {
            sb.append("- Próxima sesión: S").append(next.getWeekNumber()).append("D").append(next.getDayNumber())
                    .append(" · ").append(clampXml(next.getTitle(), 100));
            if (next.getIntensityRpeTarget() != null) {
                sb.append(" (RPE objetivo ").append(next.getIntensityRpeTarget());
                if (next.getVolumeMultiplier() != null) {
                    sb.append(", vol x").append(String.format(Locale.US, "%.2f", next.getVolumeMultiplier()));
                }
                sb.append(')');
            }
            if (next.getFocusMuscles() != null && !next.getFocusMuscles().isBlank()) {
                sb.append(" · Enfoque: ").append(clampXml(next.getFocusMuscles(), 120));
            }
            sb.append('\n');
        }
    }

    private static void appendStrengthStandardsContext(StringBuilder sb, StrengthStandardsDTO s) {
        List<LiftStandardDTO> logged = s.getLifts() != null
                ? s.getLifts().stream().filter(l -> l.getBest1RmKg() > 0).toList()
                : List.of();
        if (logged.isEmpty() && s.getPowerTotalKg() <= 0) return;
        sb.append("\nESTÁNDARES DE FUERZA BIG-6 (peso ").append(kg(s.getBodyWeightKg())).append(" kg): nivel global ")
                .append(s.getOverallTier()).append(" (").append(s.getOverallScore()).append("/100), Total SBD ")
                .append(kg(s.getPowerTotalKg())).append(" kg, DOTS ")
                .append(String.format(Locale.US, "%.1f", s.getDotsScore())).append(".\n");
        for (LiftStandardDTO l : logged) {
            sb.append("- ").append(clampXml(l.getLiftName(), 40)).append(": 1RM ").append(kg(l.getBest1RmKg()))
                    .append(" kg (").append(String.format(Locale.US, "%.2f", l.getBodyWeightRatio())).append("x BW, ")
                    .append(l.getTier());
            if (l.getNextTierName() != null && l.getKgToNextTier() > 0) {
                sb.append(" · siguiente nivel ").append(l.getNextTierName())
                        .append(" (+").append(kg(l.getKgToNextTier())).append(" kg)");
            }
            sb.append(")\n");
        }
    }

    private static void appendBodyMeasurementContext(StringBuilder sb, BodyMeasurementOverviewDTO m) {
        BodyMeasurementDTO latest = m.getLatest();
        List<String> parts = new ArrayList<>();
        if (latest.getWeightKg() != null) parts.add("peso " + kg(latest.getWeightKg()) + " kg");
        if (latest.getBodyFatPct() != null) parts.add("grasa " + String.format(Locale.US, "%.1f", latest.getBodyFatPct()) + "%");
        if (latest.getWaistCm() != null) parts.add("cintura " + kg(latest.getWaistCm()) + " cm");
        if (latest.getChestCm() != null) parts.add("pecho " + kg(latest.getChestCm()) + " cm");
        if (m.getBicepSymmetryPct() != null) parts.add("simetría bíceps " + m.getBicepSymmetryPct() + "%");
        if (m.getThighSymmetryPct() != null) parts.add("simetría muslos " + m.getThighSymmetryPct() + "%");
        if (m.getCalfSymmetryPct() != null) parts.add("simetría gemelos " + m.getCalfSymmetryPct() + "%");
        if (m.getDeltas() != null && m.getDeltas().getWeightVsBaselineKg() != null) {
            double d = m.getDeltas().getWeightVsBaselineKg();
            parts.add("delta peso vs inicio " + (d >= 0 ? "+" : "") + String.format(Locale.US, "%.1f", d) + " kg");
        }
        if (!parts.isEmpty()) {
            sb.append("\nMEDICIONES CORPORALES (").append(latest.getMeasuredOn()).append("): ")
                    .append(String.join(", ", parts)).append(".\n");
        }
    }

    private void appendWellnessAndRolling7dContext(StringBuilder sb, Long userId, LocalDate today) {
        wellnessService.findTodaySummary(userId).ifPresent(w -> {
            List<String> parts = new ArrayList<>();
            if ((w.getCaloriesConsumed() != null && w.getCaloriesConsumed() > 0)
                    || (w.getProteinG() != null && w.getProteinG() > 0)) {
                parts.add("nutrición " + w.getCaloriesConsumed() + "/" + w.getCaloriesTarget()
                        + " kcal, P " + w.getProteinG() + "/" + w.getProteinTargetG() + "g"
                        + ", C " + w.getCarbsG() + "/" + w.getCarbsTargetG() + "g"
                        + ", G " + w.getFatG() + "/" + w.getFatTargetG() + "g");
            }
            if (w.getWaterMl() != null && w.getWaterMl() > 0) {
                parts.add("agua " + w.getWaterMl() + "/" + w.getWaterTargetMl() + " ml");
            }
            if (Boolean.TRUE.equals(w.getWellbeingCheckInLogged())) {
                if (w.getSleepHours() != null && w.getSleepHours() > 0) {
                    parts.add("sueño " + String.format(Locale.US, "%.1f", w.getSleepHours()) + " h");
                }
                parts.add("energía " + w.getEnergyLevel() + "/5");
                parts.add("estrés " + w.getStressLevel() + "/5");
                if (w.getSorenessLevel() != null) {
                    parts.add("agujetas " + w.getSorenessLevel() + "/5");
                }
                parts.add("readiness " + w.getReadinessScore() + "/100 (" + clampXml(w.getReadinessLabel(), 60) + ")");
            }
            if (w.getSteps() != null && w.getSteps() > 0) {
                parts.add("pasos " + w.getSteps());
            }
            if (w.getBodyWeightKg() != null) {
                parts.add("peso corporal " + String.format(Locale.US, "%.1f", w.getBodyWeightKg()) + " kg");
            }
            if (!parts.isEmpty()) {
                sb.append("\nBIENESTAR HOY: ").append(String.join(", ", parts)).append(".\n");
            }
        });

        List<DailyWellnessLog> weekLogs = dailyWellnessLogRepository
                .findByUserIdAndLogDateBetweenOrderByLogDateAsc(userId, today.minusDays(6), today);
        if (!weekLogs.isEmpty()) {
            List<DailyWellnessLog> checkedIn = weekLogs.stream()
                    .filter(l -> Boolean.TRUE.equals(l.getWellbeingCheckInLogged()))
                    .toList();
            List<String> avgParts = new ArrayList<>();
            if (!checkedIn.isEmpty()) {
                List<Double> sleeps = checkedIn.stream()
                        .map(DailyWellnessLog::getSleepHours)
                        .filter(h -> h != null && h > 0)
                        .toList();
                if (!sleeps.isEmpty()) {
                    double avgSleep = sleeps.stream().mapToDouble(Double::doubleValue).average().orElse(0.0);
                    avgParts.add("sueño medio " + String.format(Locale.US, "%.1f", avgSleep) + " h");
                }
                double avgReadiness = checkedIn.stream().mapToInt(WellnessService::computeReadinessScore).average().orElse(70.0);
                avgParts.add("readiness medio " + Math.round(avgReadiness) + "/100 (" + checkedIn.size() + " días)");
            }
            List<DailyWellnessLog> withFood = weekLogs.stream()
                    .filter(l -> l.getCaloriesConsumed() != null && l.getCaloriesConsumed() > 0)
                    .toList();
            if (!withFood.isEmpty()) {
                double avgKcal = withFood.stream().mapToInt(DailyWellnessLog::getCaloriesConsumed).average().orElse(0);
                double avgProt = withFood.stream().mapToInt(DailyWellnessLog::getProteinG).average().orElse(0);
                avgParts.add("media nutrición " + Math.round(avgKcal) + " kcal / " + Math.round(avgProt) + "g prot");
            }
            if (!avgParts.isEmpty()) {
                sb.append("PROMEDIO BIENESTAR 7D: ").append(String.join(", ", avgParts)).append(".\n");
            }
        }
    }

    private String buildRoutinesAndClubContext(Long userId) {
        StringBuilder sb = new StringBuilder();

        List<Routine> personalRoutines = routineRepository
                .findByCreatorIdAndIsClubTemplateFalseOrderByCreatedAtDesc(userId, PageRequest.of(0, 5))
                .getContent();
        if (!personalRoutines.isEmpty()) {
            sb.append("\nRUTINAS PERSONALES: ")
                    .append(personalRoutines.stream()
                            .map(r -> clampXml(r.getName(), 60))
                            .collect(Collectors.joining(", ")))
                    .append(".\n");
        }

        // Strictly filter club memberships, upcoming classes & assigned routines to canCheckIn() orgs!
        List<OrganizationMember> memberships = organizationMemberRepository.findActiveByUserIdOrderByJoinedAtDesc(userId)
                .stream()
                .filter(m -> m.getMembershipStatus().canCheckIn())
                .toList();
        Set<Long> activeOrgIds = memberships.stream()
                .map(m -> m.getOrganization().getId())
                .collect(Collectors.toSet());
        if (!memberships.isEmpty()) {
            sb.append("\nCLUB Y ENTRENADOR:\n");
            for (OrganizationMember m : memberships.stream().limit(3).toList()) {
                sb.append("- Pertenece a ").append(clampXml(m.getOrganization().getName(), 80))
                        .append(" (").append(m.getOrganization().getOrgType().name())
                        .append(", rol ").append(m.getRole().name()).append(')');
                if (m.getAssignedCoach() != null) {
                    String coachName = m.getAssignedCoach().getDisplayName() != null
                            ? m.getAssignedCoach().getDisplayName() : m.getAssignedCoach().getUsername();
                    sb.append(", entrenador asignado: ").append(clampXml(coachName, 50));
                }
                if (m.getBodyGoalSummary() != null && !m.getBodyGoalSummary().isBlank()) {
                    sb.append(", meta coach: ").append(clampXml(m.getBodyGoalSummary(), 140));
                }
                sb.append('\n');
            }
        }
        if (!activeOrgIds.isEmpty()) {
            List<GymClassBooking> upcomingClasses = gymClassBookingRepository
                    .findUpcomingConfirmedForUser(userId, LocalDateTime.now()).stream()
                    .filter(b -> b.getGymClass() != null && b.getGymClass().getOrganization() != null
                            && activeOrgIds.contains(b.getGymClass().getOrganization().getId()))
                    .toList();
            if (!upcomingClasses.isEmpty()) {
                DateTimeFormatter fmt = DateTimeFormatter.ofPattern("d/M HH:mm");
                sb.append("- Próximas clases reservadas: ")
                        .append(upcomingClasses.stream().limit(3)
                                .map(b -> clampXml(b.getGymClass().getTitle(), 60) + " (" + b.getGymClass().getStartTime().format(fmt) + ")")
                                .collect(Collectors.joining(", ")))
                        .append('\n');
            }
            List<Routine> assigned = routineRepository.findByCreatorIdAndAssignedByOrgIsNotNullOrderByAssignedAtDesc(userId).stream()
                    .filter(r -> r.getAssignedByOrg() != null && activeOrgIds.contains(r.getAssignedByOrg().getId()))
                    .toList();
            if (!assigned.isEmpty()) {
                sb.append("- Rutinas asignadas por entrenador: ")
                        .append(assigned.stream().limit(3)
                                .map(r -> clampXml(r.getName(), 60)
                                        + (r.getTargetDaysPerWeek() != null ? " (" + r.getTargetDaysPerWeek() + " d/sem)" : "")
                                        + (r.getCoachNote() != null && !r.getCoachNote().isBlank() ? " [" + clampXml(r.getCoachNote(), 120) + "]" : ""))
                                .collect(Collectors.joining("; ")))
                        .append('\n');
            }
        }
        return sb.toString();
    }

    private String recentWorkouts(Long userId) {
        StringBuilder sb = new StringBuilder();
        DateTimeFormatter date = DateTimeFormatter.ofPattern("d/M");
        for (Workout w : workoutRepository.findCompletedByUserId(userId, PageRequest.of(0, 5))) {
            Map<String, WorkoutSet> top = new LinkedHashMap<>();
            List<WorkoutSet> working = w.getSets().stream()
                    .filter(WorkoutSet::isWorkingSet)
                    .sorted(Comparator.comparing(WorkoutSet::getId))
                    .toList();
            working.forEach(s -> top.merge(s.getExercise().getName(), s, CoachContextBuilder::pickBetterSet));
            if (top.isEmpty()) continue;

            sb.append("- ").append(w.getStartedAt().getDayOfWeek().getDisplayName(TextStyle.FULL, ES)).append(' ')
                    .append(w.getStartedAt().format(date)).append(", ")
                    .append(w.getDurationMinutes() != null ? w.getDurationMinutes() : 0).append(" min, ")
                    .append(working.size()).append(" series efectivas: ")
                    .append(top.values().stream()
                            .map(s -> clampXml(s.getExercise().getName(), 60) + " " + kg(s.getWeight()) + " kg × " + s.getReps()
                                    + (s.getRpe() != null ? " @ RPE " + kg(s.getRpe()) : ""))
                            .collect(Collectors.joining(", ")))
                    .append('\n');
        }
        return sb.toString();
    }

    /** Equal-weight tie-break prefers higher estimated1RM (then reps). */
    static WorkoutSet pickBetterSet(WorkoutSet a, WorkoutSet b) {
        double wa = a.getWeight() != null ? a.getWeight() : 0.0;
        double wb = b.getWeight() != null ? b.getWeight() : 0.0;
        if (Math.abs(wb - wa) > 0.001) {
            return wb > wa ? b : a;
        }
        double e1a = a.getEstimated1RM() != null ? a.getEstimated1RM() : 0.0;
        double e1b = b.getEstimated1RM() != null ? b.getEstimated1RM() : 0.0;
        if (Math.abs(e1b - e1a) > 0.001) {
            return e1b > e1a ? b : a;
        }
        int ra = a.getReps() != null ? a.getReps() : 0;
        int rb = b.getReps() != null ? b.getReps() : 0;
        return rb > ra ? b : a;
    }

    static ProgramDayDTO findNextIncompleteDay(TrainingProgramDTO prog) {
        if (prog == null || prog.getDays() == null) return null;
        return prog.getDays().stream()
                .filter(d -> d.getCompletedAt() == null)
                .min(Comparator.comparingInt(ProgramDayDTO::getWeekNumber)
                        .thenComparingInt(ProgramDayDTO::getDayNumber))
                .orElse(null);
    }

    private static String primaryMuscleForProfile(String profile) {
        if (profile == null || profile.isEmpty()) return null;
        return switch (profile) {
            case "squat" -> "QUADRICEPS";
            case "deadlift" -> "HAMSTRINGS";
            case "press", "pushupdip" -> "CHEST";
            case "pull" -> "BACK";
            case "curl" -> "BICEPS";
            default -> null;
        };
    }

    static String sanitize(String input) {
        if (input == null) return "";
        return input.replaceAll("[\\r\\n\\p{Cntrl}]+", " ").trim();
    }

    /** Strips XML angle brackets as well as control chars to prevent delimiter breakout inside prompt tags. */
    static String sanitizeXmlData(String input) {
        return sanitize(input).replace('<', ' ').replace('>', ' ').replaceAll("\\s+", " ").trim();
    }

    static String clampXml(String input, int maxLen) {
        String clean = sanitizeXmlData(input);
        return clean.length() <= maxLen ? clean : clean.substring(0, maxLen).trim();
    }

    static String rankLabel(String code) {
        if (code == null) return "";
        String[] parts = code.split("_");
        String tier = TIERS.getOrDefault(parts[0], parts[0]);
        if (parts.length < 2) return tier;
        return tier + " " + switch (parts[1]) {
            case "1" -> "I";
            case "2" -> "II";
            case "3" -> "III";
            default -> parts[1];
        };
    }

    static String kg(Double value) {
        if (value == null) return "0";
        return value % 1 == 0 ? String.valueOf(value.intValue()) : String.format(Locale.ROOT, "%.1f", value);
    }
}
