package com.carvigym.api.coach.service;

import com.carvigym.api.gamification.dto.StreakDTO;
import com.carvigym.api.gamification.service.StreakService;
import com.carvigym.api.progress.dto.ProgressDTO;
import com.carvigym.api.progress.service.ProgressService;
import com.carvigym.api.ranking.dto.UserRankDTO;
import com.carvigym.api.ranking.service.RankingService;
import com.carvigym.api.stats.dto.MuscleRecoveryDTO;
import com.carvigym.api.stats.dto.PersonalRecordDTO;
import com.carvigym.api.stats.dto.RecoveryDTO;
import com.carvigym.api.stats.service.RecoveryService;
import com.carvigym.api.stats.service.StatsService;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.workout.entity.Workout;
import com.carvigym.api.workout.entity.WorkoutSet;
import com.carvigym.api.workout.repository.WorkoutRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Component;
import org.springframework.transaction.support.TransactionTemplate;

import java.time.DayOfWeek;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.time.format.TextStyle;
import java.time.temporal.TemporalAdjusters;
import java.util.*;
import java.util.stream.Collectors;

/** Summarises the athlete's data as plain Spanish text for the coach's system prompt. */
@Component
@RequiredArgsConstructor
public class CoachContextBuilder {

    private static final Locale ES = Locale.forLanguageTag("es-ES");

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

    private final ProgressService progressService;
    private final StreakService streakService;
    private final StatsService statsService;
    private final RankingService rankingService;
    private final RecoveryService recoveryService;
    private final WorkoutRepository workoutRepository;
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
        sb.append("- Nombre: ").append(user.getDisplayName() != null ? user.getDisplayName() : user.getUsername())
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
        sb.append("\nÚLTIMOS ENTRENOS:\n").append(recent.isEmpty() ? "- Todavía no ha registrado ninguno.\n" : recent);

        List<PersonalRecordDTO> records = statsService.getPersonalRecords(userId);
        if (!records.isEmpty()) {
            sb.append("\nRÉCORDS PERSONALES (1RM estimado):\n");
            for (PersonalRecordDTO r : records.stream().limit(8).toList()) {
                sb.append("- ").append(r.getExerciseName()).append(": ").append(kg(r.getBest1RM()))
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
        return sb.toString();
    }

    private String recentWorkouts(Long userId) {
        StringBuilder sb = new StringBuilder();
        DateTimeFormatter date = DateTimeFormatter.ofPattern("d/M");
        for (Workout w : workoutRepository.findCompletedByUserId(userId, PageRequest.of(0, 5))) {
            // Heaviest set of each exercise, in the order they were trained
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
                            .map(s -> s.getExercise().getName() + " " + kg(s.getWeight()) + " kg × " + s.getReps())
                            .collect(Collectors.joining(", ")))
                    .append('\n');
        }
        return sb.toString();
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
