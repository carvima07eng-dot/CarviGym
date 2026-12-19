package com.carvigym.api.gamification.service;

import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.gamification.dto.WeeklySummaryDTO;
import com.carvigym.api.stats.dto.MuscleDistributionDTO;
import com.carvigym.api.workout.entity.WorkoutSet;
import com.carvigym.api.workout.repository.WorkoutRepository;
import com.carvigym.api.workout.repository.WorkoutSetRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.DayOfWeek;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.temporal.TemporalAdjusters;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

@Service
@RequiredArgsConstructor
public class WeeklySummaryService {

    private final WorkoutRepository workoutRepository;
    private final WorkoutSetRepository workoutSetRepository;
    private final StreakService streakService;

    @Transactional(readOnly = true)
    public WeeklySummaryDTO getWeeklySummary(Long userId) {
        LocalDate today = LocalDate.now();
        LocalDate weekStart = today.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY));
        LocalDateTime start = weekStart.atStartOfDay();
        LocalDateTime end = today.plusDays(1).atStartOfDay();

        LocalDate prevWeekStart = weekStart.minusWeeks(1);
        LocalDateTime prevStart = prevWeekStart.atStartOfDay();
        LocalDateTime prevEnd = weekStart.atStartOfDay();

        int totalWorkouts = (int) workoutRepository.countFinishedBetween(userId, start, end);

        Map<MuscleGroup, Double> thisWeekByMuscle = new LinkedHashMap<>();
        double thisWeekVolume = 0;
        for (Object[] row : workoutSetRepository.findVolumeByMuscleGroupBetween(userId, start, end)) {
            MuscleGroup mg = (MuscleGroup) row[0];
            double v = row[1] != null ? ((Number) row[1]).doubleValue() : 0.0;
            if (v > 0) {
                thisWeekByMuscle.put(mg, v);
                thisWeekVolume += v;
            }
        }

        double lastWeekVolume = 0;
        for (Object[] row : workoutSetRepository.findVolumeByMuscleGroupBetween(userId, prevStart, prevEnd)) {
            if (row[1] != null) {
                lastWeekVolume += ((Number) row[1]).doubleValue();
            }
        }

        double volumeChangePercent = lastWeekVolume > 0
                ? ((thisWeekVolume - lastWeekVolume) / lastWeekVolume) * 100
                : 0;

        List<MuscleDistributionDTO> distribution = new ArrayList<>();
        for (Map.Entry<MuscleGroup, Double> entry : thisWeekByMuscle.entrySet()) {
            double v = entry.getValue();
            distribution.add(MuscleDistributionDTO.builder()
                    .muscleGroup(entry.getKey().name())
                    .volume(v)
                    .percentage(thisWeekVolume > 0 ? Math.round((v / thisWeekVolume) * 1000.0) / 10.0 : 0)
                    .build());
        }
        distribution.sort((a, b) -> Double.compare(b.getVolume(), a.getVolume()));

        int currentStreak = streakService.getStreak(userId).getCurrentStreak();
        List<String> newPRs = findWeeklyPRs(userId, start);

        return WeeklySummaryDTO.builder()
                .totalWorkouts(totalWorkouts)
                .totalVolume(thisWeekVolume)
                .newPRs(newPRs)
                .muscleDistribution(distribution)
                .volumeChangePercent(Math.round(volumeChangePercent * 10.0) / 10.0)
                .currentStreak(currentStreak)
                .build();
    }

    private List<String> findWeeklyPRs(Long userId, LocalDateTime weekStart) {
        List<WorkoutSet> setsThisWeek = workoutSetRepository.findByUserSince(userId, weekStart);
        if (setsThisWeek.isEmpty()) return List.of();

        Map<Long, Double> bestThisWeek = new HashMap<>();
        Map<Long, String> exerciseNames = new HashMap<>();
        for (WorkoutSet s : setsThisWeek) {
            if (!s.isWorkingSet()) continue;
            double e1rm = s.getEstimated1RM() != null ? s.getEstimated1RM() : 0.0;
            if (e1rm <= 0 && s.getReps() != null && s.getReps() > 0) {
                double weight = s.getWeight() != null ? s.getWeight() : 0.0;
                e1rm = com.carvigym.api.common.util.OneRMCalculator.calculate(weight, s.getReps());
            }
            if (e1rm <= 0) continue;
            Long exId = s.getExercise().getId();
            bestThisWeek.merge(exId, e1rm, Math::max);
            exerciseNames.putIfAbsent(exId, s.getExercise().getName());
        }
        if (bestThisWeek.isEmpty()) return List.of();

        Map<Long, Double> bestBefore = new HashMap<>();
        for (Object[] row : workoutSetRepository.findBest1RMByUserAndExercisesBefore(
                userId, bestThisWeek.keySet(), weekStart)) {
            if (row[1] != null) {
                bestBefore.put((Long) row[0], ((Number) row[1]).doubleValue());
            }
        }

        List<String> prs = new ArrayList<>();
        for (Map.Entry<Long, Double> e : bestThisWeek.entrySet()) {
            Double prev = bestBefore.get(e.getKey());
            if (prev == null || prev <= 0.0 || e.getValue() > prev) {
                prs.add(exerciseNames.get(e.getKey()));
            }
        }
        prs.sort(String::compareTo);
        return prs;
    }
}
