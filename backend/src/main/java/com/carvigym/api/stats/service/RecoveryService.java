package com.carvigym.api.stats.service;

import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.entity.ExerciseCategory;
import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.exercise.repository.ExerciseRepository;
import com.carvigym.api.stats.dto.MuscleRecoveryDTO;
import com.carvigym.api.stats.dto.RecoveryDTO;
import com.carvigym.api.stats.dto.SuggestedExerciseDTO;
import com.carvigym.api.stats.dto.WorkoutSuggestionDTO;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.workout.entity.WorkoutSet;
import com.carvigym.api.workout.repository.WorkoutSetRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Duration;
import java.time.LocalDateTime;
import java.util.*;
import java.util.stream.Collectors;

import static com.carvigym.api.exercise.entity.MuscleGroup.*;

/**
 * Estimates how recovered each muscle is from the sets trained recently and suggests what to
 * train today. Each set adds fatigue that decays exponentially; small muscles recover faster.
 */
@Service
@RequiredArgsConstructor
public class RecoveryService {

    /** Fatigue points per fresh set: eight hard sets right now leave a muscle at 0% recovery. */
    static final double FATIGUE_PER_SET = 12.5;
    /** Below this much fatigue a muscle counts as fresh. */
    static final double FRESH_FATIGUE = 15;
    static final int WINDOW_HOURS = 120;

    private static final Map<MuscleGroup, String> NAMES = Map.ofEntries(
            Map.entry(CHEST, "pecho"), Map.entry(BACK, "espalda"), Map.entry(SHOULDERS, "hombros"),
            Map.entry(BICEPS, "bíceps"), Map.entry(TRICEPS, "tríceps"), Map.entry(FOREARMS, "antebrazos"),
            Map.entry(QUADRICEPS, "cuádriceps"), Map.entry(HAMSTRINGS, "isquios"), Map.entry(GLUTES, "glúteos"),
            Map.entry(CALVES, "gemelos"), Map.entry(ABS, "abdomen"), Map.entry(CORE, "core"),
            Map.entry(TRAPS, "trapecio"), Map.entry(LATS, "dorsales"));

    private record Slot(MuscleGroup muscle, int exercises) {}

    private record Template(String type, String title, List<Slot> slots) {
        List<MuscleGroup> muscles() {
            return slots.stream().map(Slot::muscle).collect(Collectors.toList());
        }
    }

    private static final List<Template> TEMPLATES = List.of(
            new Template("PUSH", "Empuje", List.of(new Slot(CHEST, 2), new Slot(SHOULDERS, 1), new Slot(TRICEPS, 1))),
            new Template("PULL", "Tirón", List.of(new Slot(BACK, 2), new Slot(LATS, 1), new Slot(BICEPS, 1),
                    new Slot(TRAPS, 1))),
            new Template("LEGS", "Pierna", List.of(new Slot(QUADRICEPS, 2), new Slot(HAMSTRINGS, 1),
                    new Slot(GLUTES, 1), new Slot(CALVES, 1))),
            new Template("ARMS_CORE", "Brazos y core", List.of(new Slot(BICEPS, 1), new Slot(TRICEPS, 1),
                    new Slot(FOREARMS, 1), new Slot(ABS, 2))));

    private final WorkoutSetRepository workoutSetRepository;
    private final ExerciseRepository exerciseRepository;
    private final UserRepository userRepository;

    /** Hours for a muscle's fatigue to fall to 1/e; bigger muscles take longer. */
    static double tau(MuscleGroup muscle) {
        return switch (muscle) {
            case CHEST, BACK, LATS, QUADRICEPS, HAMSTRINGS, GLUTES -> 40;
            case SHOULDERS, TRAPS -> 32;
            default -> 24;
        };
    }

    /** Fatigue of a muscle given how many hours ago each of its sets was done. */
    static double fatigue(MuscleGroup muscle, Collection<Double> hoursAgo) {
        double load = 0;
        for (double h : hoursAgo) load += Math.exp(-Math.max(h, 0) / tau(muscle));
        return Math.min(100, load * FATIGUE_PER_SET);
    }

    static int hoursUntilFresh(MuscleGroup muscle, double fatigue) {
        if (fatigue <= FRESH_FATIGUE) return 0;
        return (int) Math.ceil(tau(muscle) * Math.log(fatigue / FRESH_FATIGUE));
    }

    static String status(int recovery) {
        if (recovery >= 85) return "FRESH";
        if (recovery >= 50) return "RECOVERING";
        return "FATIGUED";
    }

    @Transactional(readOnly = true)
    public RecoveryDTO getRecovery(Long userId) {
        return computeRecovery(userId, LocalDateTime.now());
    }

    RecoveryDTO computeRecovery(Long userId, LocalDateTime now) {
        Map<MuscleGroup, List<Double>> hoursByMuscle = new EnumMap<>(MuscleGroup.class);
        for (WorkoutSet s : workoutSetRepository.findByUserSince(userId, now.minusHours(WINDOW_HOURS))) {
            if (s.getCompletedAt() == null) continue;
            double hours = Duration.between(s.getCompletedAt(), now).toMinutes() / 60.0;
            hoursByMuscle.computeIfAbsent(s.getExercise().getMuscleGroup(), m -> new ArrayList<>()).add(hours);
        }
        Map<MuscleGroup, LocalDateTime> lastTrained = new EnumMap<>(MuscleGroup.class);
        for (Object[] row : workoutSetRepository.findLastTrainedByMuscle(userId)) {
            lastTrained.put((MuscleGroup) row[0], (LocalDateTime) row[1]);
        }

        Map<MuscleGroup, Integer> recovery = new EnumMap<>(MuscleGroup.class);
        List<MuscleRecoveryDTO> muscles = new ArrayList<>();
        for (MuscleGroup m : MuscleGroup.values()) {
            List<Double> hours = hoursByMuscle.getOrDefault(m, List.of());
            double f = fatigue(m, hours);
            int r = (int) Math.round(100 - f);
            recovery.put(m, r);
            muscles.add(MuscleRecoveryDTO.builder()
                    .muscleGroup(m.name())
                    .recovery(r)
                    .status(status(r))
                    .hoursUntilFresh(hoursUntilFresh(m, f))
                    .recentSets((int) hours.stream().filter(h -> h <= 72).count())
                    .lastTrainedAt(lastTrained.get(m))
                    .build());
        }
        int overall = (int) Math.round(recovery.values().stream().mapToInt(Integer::intValue).average().orElse(100));

        return RecoveryDTO.builder()
                .overall(overall)
                .muscles(muscles)
                .suggestion(suggest(userId, recovery, lastTrained, now))
                .build();
    }

    private WorkoutSuggestionDTO suggest(Long userId, Map<MuscleGroup, Integer> recovery,
                                         Map<MuscleGroup, LocalDateTime> lastTrained, LocalDateTime now) {
        Template best = null;
        int bestReadiness = 0;
        double bestScore = Double.NEGATIVE_INFINITY;
        for (Template t : TEMPLATES) {
            int readiness = readiness(t, recovery);
            // Among equally recovered options prefer whatever has waited longest (up to a week)
            double daysIdle = t.muscles().stream()
                    .map(m -> lastTrained.get(m) == null ? 7.0
                            : Math.min(7.0, Duration.between(lastTrained.get(m), now).toHours() / 24.0))
                    .mapToDouble(Double::doubleValue).average().orElse(7);
            double score = readiness + daysIdle;
            if (score > bestScore) {
                best = t;
                bestScore = score;
                bestReadiness = readiness;
            }
        }

        if (best == null || bestReadiness < 50) {
            return WorkoutSuggestionDTO.builder()
                    .type("REST")
                    .title("Descanso activo")
                    .reason("Todo tu cuerpo está por debajo del 50 %. Hoy toca recuperar: camina, estira y duerme bien.")
                    .readiness(bestReadiness)
                    .muscles(List.of())
                    .exercises(List.of())
                    .build();
        }

        List<String> names = best.muscles().stream().distinct().map(NAMES::get).collect(Collectors.toList());
        String reason = (bestReadiness >= 85 ? "Listos al " + bestReadiness + " %: " : "Lo más recuperado (" + bestReadiness + " %): ")
                + joinSpanish(names) + ".";
        return WorkoutSuggestionDTO.builder()
                .type(best.type())
                .title(best.title())
                .reason(reason)
                .readiness(bestReadiness)
                .muscles(best.muscles().stream().distinct().map(Enum::name).collect(Collectors.toList()))
                .exercises(pickExercises(userId, best))
                .build();
    }

    private static int readiness(Template t, Map<MuscleGroup, Integer> recovery) {
        int total = 0, weight = 0;
        for (Slot s : t.slots()) {
            total += recovery.get(s.muscle()) * s.exercises();
            weight += s.exercises();
        }
        return weight == 0 ? 100 : Math.round((float) total / weight);
    }

    /** The user's most used exercises per muscle first, then compound lifts from the catalogue. */
    private List<SuggestedExerciseDTO> pickExercises(Long userId, Template template) {
        User user = userRepository.findById(userId).orElseThrow();
        Map<Long, Long> usage = new HashMap<>();
        for (Object[] row : workoutSetRepository.countSetsByExercise(userId)) {
            usage.put((Long) row[0], (Long) row[1]);
        }
        String goal = user.getFitnessGoal() != null ? user.getFitnessGoal() : "GENERAL";
        int reps = switch (goal) {
            case "STRENGTH" -> 5;
            case "FAT_LOSS" -> 12;
            case "ENDURANCE" -> 15;
            default -> 10;
        };
        int rest = switch (goal) {
            case "STRENGTH" -> 150;
            case "FAT_LOSS" -> 60;
            case "ENDURANCE" -> 45;
            default -> 90;
        };

        Set<Long> used = new HashSet<>();
        List<SuggestedExerciseDTO> picked = new ArrayList<>();
        for (Slot slot : template.slots()) {
            List<Exercise> candidates = exerciseRepository.findByMuscleGroup(slot.muscle()).stream()
                    .filter(e -> Boolean.TRUE.equals(e.getIsDefault())
                            || (e.getCreatedBy() != null && e.getCreatedBy().getId().equals(userId)))
                    .filter(e -> !used.contains(e.getId()))
                    .sorted(Comparator.comparingLong((Exercise e) -> usage.getOrDefault(e.getId(), 0L)).reversed()
                            .thenComparing(e -> e.getCategory() == ExerciseCategory.COMPOUND ? 0 : 1)
                            .thenComparing(Exercise::getId))
                    .limit(slot.exercises())
                    .collect(Collectors.toList());
            for (Exercise e : candidates) {
                used.add(e.getId());
                boolean compound = e.getCategory() == ExerciseCategory.COMPOUND;
                picked.add(SuggestedExerciseDTO.builder()
                        .exerciseId(e.getId())
                        .name(e.getName())
                        .muscleGroup(e.getMuscleGroup().name())
                        .category(e.getCategory().name())
                        .sets(compound && "STRENGTH".equals(goal) ? 4 : 3)
                        .reps(reps)
                        .restSeconds(compound ? rest : Math.max(45, rest - 30))
                        .build());
            }
        }
        return picked;
    }

    private static String joinSpanish(List<String> items) {
        if (items.isEmpty()) return "";
        if (items.size() == 1) return items.get(0);
        return String.join(", ", items.subList(0, items.size() - 1)) + " y " + items.get(items.size() - 1);
    }
}
