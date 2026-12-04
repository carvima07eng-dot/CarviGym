package com.carvigym.api.coach.service;

import com.carvigym.api.gamification.dto.StreakDTO;
import com.carvigym.api.gamification.service.StreakService;
import com.carvigym.api.organization.entity.GymClassBooking;
import com.carvigym.api.organization.entity.OrganizationMember;
import com.carvigym.api.organization.repository.GymClassBookingRepository;
import com.carvigym.api.organization.repository.OrganizationMemberRepository;
import com.carvigym.api.progress.dto.ProgressDTO;
import com.carvigym.api.progress.service.ProgressService;
import com.carvigym.api.ranking.dto.UserRankDTO;
import com.carvigym.api.ranking.service.RankingService;
import com.carvigym.api.routine.entity.Routine;
import com.carvigym.api.routine.repository.RoutineRepository;
import com.carvigym.api.stats.dto.BiomechanicsDTO;
import com.carvigym.api.stats.dto.MuscleRecoveryDTO;
import com.carvigym.api.stats.dto.PersonalRecordDTO;
import com.carvigym.api.stats.dto.RecoveryDTO;
import com.carvigym.api.stats.service.RecoveryService;
import com.carvigym.api.stats.service.StatsService;
import com.carvigym.api.user.entity.User;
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

/** Summarises the athlete's data as plain Spanish text for the coach's system prompt. */
@Component
@RequiredArgsConstructor
public class CoachContextBuilder {

    private static final Locale ES = Locale.forLanguageTag("es-ES");
    private static final long SPOTTER_CACHE_TTL_SECONDS = 300;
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

    private final Map<Long, CachedSpotterContext> spotterContextCache = new ConcurrentHashMap<>();

    private final ProgressService progressService;
    private final StreakService streakService;
    private final StatsService statsService;
    private final RankingService rankingService;
    private final RecoveryService recoveryService;
    private final WellnessService wellnessService;
    private final WorkoutRepository workoutRepository;
    private final OrganizationMemberRepository organizationMemberRepository;
    private final GymClassBookingRepository gymClassBookingRepository;
    private final RoutineRepository routineRepository;
    private final TransactionTemplate transactionTemplate;

    public String build(User user) {
        Long userId = user.getId();
        LocalDate today = LocalDate.now();
        LocalDate weekStart = today.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY));
        long thisWeek = workoutRepository.countFinishedBetween(userId,
                weekStart.atStartOfDay(), weekStart.plusWeeks(1).atStartOfDay());
        ProgressDTO progress = progressService.getProgress(userId);
        StreakDTO streak = streakService.getStreak(userId);

        StringBuilder sb = new StringBuilder();
        sb.append("DATOS DEL ATLETA (hoy es ")
                .append(today.getDayOfWeek().getDisplayName(TextStyle.FULL, ES)).append(' ')
                .append(today.format(DateTimeFormatter.ofPattern("d/M/yyyy"))).append("):\n");
        sb.append("- Nombre: ").append(sanitize(user.getDisplayName() != null ? user.getDisplayName() : user.getUsername()))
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

        String recent = transactionTemplate.execute(status -> recentWorkouts(userId));
        sb.append("\nÚLTIMOS ENTRENOS:\n").append(recent == null || recent.isEmpty() ? "- Todavía no ha registrado ninguno.\n" : recent);

        List<PersonalRecordDTO> records = statsService.getPersonalRecords(userId);
        if (!records.isEmpty()) {
            sb.append("\nRÉCORDS PERSONALES (1RM estimado):\n");
            for (PersonalRecordDTO r : records.stream().limit(8).toList()) {
                sb.append("- ").append(sanitize(r.getExerciseName())).append(": ").append(kg(r.getBest1RM()))
                        .append(" kg (mejor serie: ").append(kg(r.getMaxWeight())).append(" kg)\n");
            }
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
            sb.append("Entreno que sugiere la app para hoy: ").append(recovery.getSuggestion().getTitle())
                    .append(" (").append(recovery.getSuggestion().getReason()).append(")\n");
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
                sb.append(" Alertas: ").append(String.join(" | ", bio.getAlerts()));
            }
            sb.append('\n');
        }

        // Full Wellness context (only report nutrition when meals > 0; recovery metrics when checked in)
        wellnessService.findTodaySummary(userId).ifPresent(w -> {
            List<String> parts = new ArrayList<>();
            if ((w.getCaloriesConsumed() != null && w.getCaloriesConsumed() > 0)
                    || (w.getProteinG() != null && w.getProteinG() > 0)) {
                parts.add("nutrición registrada " + w.getCaloriesConsumed() + "/" + w.getCaloriesTarget()
                        + " kcal y " + w.getProteinG() + "/" + w.getProteinTargetG() + " g proteína");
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
                parts.add("readiness " + w.getReadinessScore() + "/100");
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

        // Club / Organization, booked classes & assigned routines context
        String clubContext = transactionTemplate.execute(status -> buildClubContext(userId));
        if (clubContext != null && !clubContext.isBlank()) {
            sb.append(clubContext);
        }

        return sb.toString();
    }

    /** Compact cached athlete summary (<150 tokens) for ultra-fast live Spotter voice replies. */
    public String buildCompactSpotterContext(User user) {
        Long userId = user.getId();
        Instant now = Instant.now();
        CachedSpotterContext cached = spotterContextCache.get(userId);
        if (cached != null && cached.expiresAt().isAfter(now)) {
            return cached.text();
        }
        StringBuilder sb = new StringBuilder();
        sb.append("PERFIL ATLETA: ")
                .append(sanitize(user.getDisplayName() != null ? user.getDisplayName() : user.getUsername()))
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
            sb.append(" · Top PRs: ").append(prs.stream().limit(3)
                    .map(r -> sanitize(r.getExerciseName()) + " " + kg(r.getMaxWeight()) + "kg")
                    .collect(Collectors.joining(", ")));
        }
        String text = sb.toString();
        if (spotterContextCache.size() >= SPOTTER_CACHE_MAX_SIZE) {
            spotterContextCache.entrySet().removeIf(e -> e.getValue().expiresAt().isBefore(now));
            if (spotterContextCache.size() >= SPOTTER_CACHE_MAX_SIZE) {
                spotterContextCache.clear();
            }
        }
        spotterContextCache.put(userId, new CachedSpotterContext(text, now.plusSeconds(SPOTTER_CACHE_TTL_SECONDS)));
        return text;
    }

    private String buildClubContext(Long userId) {
        StringBuilder sb = new StringBuilder();
        List<OrganizationMember> memberships = organizationMemberRepository.findActiveByUserIdOrderByJoinedAtDesc(userId);
        if (!memberships.isEmpty()) {
            sb.append("\nCLUB Y ENTRENADOR:\n");
            for (OrganizationMember m : memberships.stream().limit(3).toList()) {
                sb.append("- Pertenece a ").append(sanitize(m.getOrganization().getName()))
                        .append(" (").append(m.getOrganization().getOrgType().name())
                        .append(", rol ").append(m.getRole().name()).append(')');
                if (m.getAssignedCoach() != null) {
                    String coachName = m.getAssignedCoach().getDisplayName() != null
                            ? m.getAssignedCoach().getDisplayName() : m.getAssignedCoach().getUsername();
                    sb.append(", entrenador asignado: ").append(sanitize(coachName));
                }
                if (m.getBodyGoalSummary() != null && !m.getBodyGoalSummary().isBlank()) {
                    sb.append(", meta coach: ").append(sanitize(m.getBodyGoalSummary()));
                }
                sb.append('\n');
            }
        }
        List<GymClassBooking> upcomingClasses = gymClassBookingRepository
                .findUpcomingConfirmedForUser(userId, LocalDateTime.now());
        if (!upcomingClasses.isEmpty()) {
            DateTimeFormatter fmt = DateTimeFormatter.ofPattern("d/M HH:mm");
            sb.append("- Próximas clases reservadas: ")
                    .append(upcomingClasses.stream().limit(3)
                            .map(b -> sanitize(b.getGymClass().getTitle()) + " (" + b.getGymClass().getStartTime().format(fmt) + ")")
                            .collect(Collectors.joining(", ")))
                    .append('\n');
        }
        List<Routine> assigned = routineRepository.findByCreatorIdAndAssignedByOrgIsNotNullOrderByAssignedAtDesc(userId);
        if (!assigned.isEmpty()) {
            sb.append("- Rutinas asignadas por entrenador: ")
                    .append(assigned.stream().limit(3)
                            .map(r -> sanitize(r.getName())
                                    + (r.getTargetDaysPerWeek() != null ? " (" + r.getTargetDaysPerWeek() + " d/sem)" : "")
                                    + (r.getCoachNote() != null && !r.getCoachNote().isBlank() ? " [" + sanitize(r.getCoachNote()) + "]" : ""))
                            .collect(Collectors.joining("; ")))
                    .append('\n');
        }
        return sb.toString();
    }

    private String recentWorkouts(Long userId) {
        StringBuilder sb = new StringBuilder();
        DateTimeFormatter date = DateTimeFormatter.ofPattern("d/M");
        for (Workout w : workoutRepository.findCompletedByUserId(userId, PageRequest.of(0, 5))) {
            Map<String, WorkoutSet> top = new LinkedHashMap<>();
            w.getSets().stream()
                    .sorted(Comparator.comparing(WorkoutSet::getId))
                    .forEach(s -> top.merge(s.getExercise().getName(), s,
                            (a, b) -> b.getWeight() > a.getWeight() ? b : a));
            sb.append("- ").append(w.getStartedAt().getDayOfWeek().getDisplayName(TextStyle.FULL, ES)).append(' ')
                    .append(w.getStartedAt().format(date)).append(", ")
                    .append(w.getDurationMinutes() != null ? w.getDurationMinutes() : 0).append(" min, ")
                    .append(w.getSets().size()).append(" series: ")
                    .append(top.values().stream()
                            .map(s -> sanitize(s.getExercise().getName()) + " " + kg(s.getWeight()) + " kg × " + s.getReps())
                            .collect(Collectors.joining(", ")))
                    .append('\n');
        }
        return sb.toString();
    }

    static String sanitize(String input) {
        if (input == null) return "";
        return input.replaceAll("[\\r\\n\\p{Cntrl}]+", " ").trim();
    }

    /** Strips XML angle brackets as well as control chars to prevent delimiter breakout inside prompt tags. */
    static String sanitizeXmlData(String input) {
        return sanitize(input).replace('<', ' ').replace('>', ' ').replaceAll("\\s+", " ").trim();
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

    private static String kg(Double value) {
        if (value == null) return "0";
        return value % 1 == 0 ? String.valueOf(value.intValue()) : String.format(Locale.ROOT, "%.1f", value);
    }
}
