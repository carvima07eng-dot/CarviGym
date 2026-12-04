package com.carvigym.api.stats.service;

import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.gamification.entity.Streak;
import com.carvigym.api.gamification.repository.StreakRepository;
import com.carvigym.api.progress.entity.UserProgress;
import com.carvigym.api.progress.repository.UserProgressRepository;
import com.carvigym.api.progress.repository.XpEventRepository;
import com.carvigym.api.progress.service.ProgressService;
import com.carvigym.api.stats.dto.WrappedDTO;
import com.carvigym.api.stats.dto.WrappedMuscleDTO;
import com.carvigym.api.stats.dto.WrappedRecordDTO;
import com.carvigym.api.workout.entity.Workout;
import com.carvigym.api.workout.entity.WorkoutSet;
import com.carvigym.api.workout.repository.WorkoutRepository;
import com.carvigym.api.workout.repository.WorkoutSetRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.DayOfWeek;
import java.time.LocalDateTime;
import java.time.YearMonth;
import java.time.format.TextStyle;
import java.util.*;
import java.util.function.Function;
import java.util.stream.Collectors;

/** Builds the monthly "Wrapped" recap: totals, favourites, records and a training archetype. */
@Service
@RequiredArgsConstructor
public class WrappedService {

    private static final Locale ES = Locale.forLanguageTag("es-ES");

    private final WorkoutRepository workoutRepository;
    private final WorkoutSetRepository workoutSetRepository;
    private final StreakRepository streakRepository;
    private final UserProgressRepository progressRepository;
    private final XpEventRepository xpEventRepository;

    @Transactional(readOnly = true)
    public WrappedDTO getWrapped(Long userId, YearMonth month) {
        LocalDateTime start = month.atDay(1).atStartOfDay();
        LocalDateTime end = month.plusMonths(1).atDay(1).atStartOfDay();
        List<Workout> workouts = workoutRepository.findFinishedBetween(userId, start, end);
        List<Workout> previous = workoutRepository.findFinishedBetween(userId,
                month.minusMonths(1).atDay(1).atStartOfDay(), start);
        List<WorkoutSet> sets = workouts.stream().flatMap(w -> w.getSets().stream()).collect(Collectors.toList());

        double volume = workouts.stream().mapToDouble(w -> w.getTotalVolume() != null ? w.getTotalVolume() : 0).sum();
        double previousVolume = previous.stream()
                .mapToDouble(w -> w.getTotalVolume() != null ? w.getTotalVolume() : 0).sum();
        int reps = sets.stream().mapToInt(s -> s.getReps() != null ? s.getReps() : 0).sum();

        WrappedDTO.WrappedDTOBuilder dto = WrappedDTO.builder()
                .year(month.getYear())
                .month(month.getMonthValue())
                .monthLabel(month.getMonth().getDisplayName(TextStyle.FULL, ES) + " " + month.getYear())
                .workouts(workouts.size())
                .activeDays((int) workouts.stream().map(w -> w.getStartedAt().toLocalDate()).distinct().count())
                .minutes(workouts.stream().mapToInt(w -> w.getDurationMinutes() != null ? w.getDurationMinutes() : 0).sum())
                .longestWorkoutMinutes(workouts.stream()
                        .mapToInt(w -> w.getDurationMinutes() != null ? w.getDurationMinutes() : 0).max().orElse(0))
                .volume(volume)
                .sets(sets.size())
                .reps(reps)
                .previousWorkouts(previous.size())
                .previousVolume(previousVolume)
                .volumeChangePct(previousVolume > 0 ? (int) Math.round((volume - previousVolume) * 100 / previousVolume) : null)
                .longestStreak(streakRepository.findByUserId(userId).map(Streak::getLongestStreak).orElse(0))
                .xpEarned(xpEventRepository.sumByUserBetween(userId, start, end))
                .level(ProgressService.levelOf(progressRepository.findByUserId(userId)
                        .map(UserProgress::getTotalXp).orElse(0L)).getLevel())
                .volumePercentile(volumePercentile(userId, volume, start, end))
                .records(records(userId, sets, start));

        // Favourite exercise by sets, ties broken by volume (keyed by ID, never JPA entity equality)
        Map<Long, Exercise> exerciseById = new HashMap<>();
        Map<Long, List<WorkoutSet>> byExerciseId = new HashMap<>();
        for (WorkoutSet s : sets) {
            Exercise ex = s.getExercise();
            exerciseById.putIfAbsent(ex.getId(), ex);
            byExerciseId.computeIfAbsent(ex.getId(), k -> new ArrayList<>()).add(s);
        }
        byExerciseId.entrySet().stream()
                .max(Comparator.comparingInt((Map.Entry<Long, List<WorkoutSet>> e) -> e.getValue().size())
                        .thenComparingDouble(e -> volumeOf(e.getValue())))
                .ifPresent(e -> {
                    Exercise ex = exerciseById.get(e.getKey());
                    dto.topExerciseId(ex.getId())
                            .topExercise(ex.getName())
                            .topExerciseSets(e.getValue().size())
                            .topExerciseVolume(volumeOf(e.getValue()));
                });

        dto.topMuscles(sets.stream()
                .collect(Collectors.groupingBy(s -> s.getExercise().getMuscleGroup().name(), Collectors.counting()))
                .entrySet().stream()
                .sorted(Map.Entry.<String, Long>comparingByValue().reversed())
                .limit(5)
                .map(e -> new WrappedMuscleDTO(e.getKey(), e.getValue().intValue()))
                .collect(Collectors.toList()));

        dto.favoriteDay(mostCommon(workouts, w -> w.getStartedAt().getDayOfWeek()).map(DayOfWeek::name).orElse(null));
        dto.favoriteTime(mostCommon(workouts, w -> timeOfDay(w.getStartedAt().getHour())).orElse(null));

        String[] archetype = archetype(workouts, sets);
        return dto.archetype(archetype[0]).archetypeDescription(archetype[1]).build();
    }

    private static double volumeOf(List<WorkoutSet> sets) {
        return sets.stream().mapToDouble(s -> s.getWeight() * s.getReps()).sum();
    }

    static String timeOfDay(int hour) {
        if (hour >= 5 && hour < 12) return "MORNING";
        if (hour >= 12 && hour < 17) return "AFTERNOON";
        if (hour >= 17 && hour < 22) return "EVENING";
        return "NIGHT";
    }

    private static <T> Optional<T> mostCommon(List<Workout> workouts, Function<Workout, T> key) {
        return workouts.stream()
                .collect(Collectors.groupingBy(key, LinkedHashMap::new, Collectors.counting()))
                .entrySet().stream()
                .max(Map.Entry.comparingByValue())
                .map(Map.Entry::getKey);
    }

    /** Exercises whose best estimated 1RM this month beats everything before the month. */
    private List<WrappedRecordDTO> records(Long userId, List<WorkoutSet> sets, LocalDateTime monthStart) {
        Map<Long, Exercise> exerciseById = new HashMap<>();
        Map<Long, Double> best = new HashMap<>();
        for (WorkoutSet s : sets) {
            if (s.getEstimated1RM() != null) {
                Exercise ex = s.getExercise();
                exerciseById.putIfAbsent(ex.getId(), ex);
                best.merge(ex.getId(), s.getEstimated1RM(), Math::max);
            }
        }
        if (best.isEmpty()) return List.of();

        Map<Long, Double> beforeByExercise = new HashMap<>();
        for (Object[] row : workoutSetRepository.findBest1RMByUserAndExercisesBefore(
                userId, best.keySet(), monthStart)) {
            if (row[1] != null) {
                beforeByExercise.put((Long) row[0], ((Number) row[1]).doubleValue());
            }
        }

        List<WrappedRecordDTO> records = new ArrayList<>();
        for (Map.Entry<Long, Double> e : best.entrySet()) {
            Double before = beforeByExercise.get(e.getKey());
            if (before != null && before > 0 && e.getValue() > before) {
                Exercise ex = exerciseById.get(e.getKey());
                records.add(new WrappedRecordDTO(ex.getId(), ex.getName(), e.getValue(), before));
            }
        }
        records.sort(Comparator.comparingDouble((WrappedRecordDTO r) -> r.getOneRM() - r.getPrevious()).reversed());
        return records;
    }

    private int volumePercentile(Long userId, double volume, LocalDateTime start, LocalDateTime end) {
        List<Object[]> rows = workoutRepository.sumVolumeByUserBetween(start, end);
        long others = rows.stream().filter(r -> !userId.equals(r[0])).count();
        if (others == 0) return volume > 0 ? 100 : 0;
        long below = rows.stream()
                .filter(r -> !userId.equals(r[0]))
                .filter(r -> r[1] == null || ((Number) r[1]).doubleValue() < volume)
                .count();
        return (int) Math.round(below * 100.0 / others);
    }

    /** A playful label for how the user trained this month; the first matching rule wins. */
    static String[] archetype(List<Workout> workouts, List<WorkoutSet> sets) {
        if (workouts.isEmpty()) {
            return new String[]{"En pausa", "Este mes no hubo entrenos. El próximo es tuyo."};
        }
        double avgReps = sets.stream().mapToInt(s -> s.getReps() != null ? s.getReps() : 0).average().orElse(0);
        double setsPerWorkout = (double) sets.size() / workouts.size();
        long mornings = workouts.stream().filter(w -> w.getStartedAt().getHour() < 10).count();
        long nights = workouts.stream().filter(w -> w.getStartedAt().getHour() >= 21).count();
        long muscles = sets.stream().map(s -> s.getExercise().getMuscleGroup()).distinct().count();

        if (workouts.size() >= 12) return new String[]{"Imparable", "Constancia de élite: casi un día sí y otro no."};
        if (avgReps > 0 && avgReps <= 6) return new String[]{"Bestia de fuerza", "Pocas reps, mucho peso. Lo tuyo es levantar pesado."};
        if (setsPerWorkout >= 18) return new String[]{"Máquina de volumen", "Series y más series: nadie te gana en volumen."};
        if (mornings * 2 >= workouts.size()) return new String[]{"El Madrugador", "Entrenas antes de que el mundo despierte."};
        if (nights * 2 >= workouts.size()) return new String[]{"Búho nocturno", "Cuando todos se van a dormir, tú entrenas."};
        if (muscles >= 10) return new String[]{"Atleta completo", "Trabajas todo el cuerpo con equilibrio."};
        return new String[]{"En construcción", "Cada entreno suma. El mes que viene, a por más."};
    }
}
