package com.carvigym.api.gamification.service;

import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.gamification.dto.WeeklySummaryDTO;
import com.carvigym.api.stats.dto.MuscleDistributionDTO;
import com.carvigym.api.workout.entity.Workout;
import com.carvigym.api.workout.repository.WorkoutRepository;
import com.carvigym.api.workout.repository.WorkoutSetRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;

import java.time.DayOfWeek;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.temporal.TemporalAdjusters;
import java.util.ArrayList;
import java.util.List;

@Service
@RequiredArgsConstructor
public class WeeklySummaryService {

    private final WorkoutRepository workoutRepository;
    private final WorkoutSetRepository workoutSetRepository;
    private final StreakService streakService;

    public WeeklySummaryDTO getWeeklySummary(Long userId) {
        LocalDate today = LocalDate.now();
        LocalDate weekStart = today.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY));
        LocalDateTime start = weekStart.atStartOfDay();
        LocalDateTime end = today.plusDays(1).atStartOfDay();

        LocalDate prevWeekStart = weekStart.minusWeeks(1);
        LocalDateTime prevStart = prevWeekStart.atStartOfDay();
        LocalDateTime prevEnd = weekStart.atStartOfDay();

        List<Workout> thisWeekWorkouts = workoutRepository.findByUserIdAndDateRange(userId, start, end);
        List<Workout> lastWeekWorkouts = workoutRepository.findByUserIdAndDateRange(userId, prevStart, prevEnd);

        int totalWorkouts = (int) thisWeekWorkouts.stream().filter(w -> w.getFinishedAt() != null).count();

        double thisWeekVolume = 0;
        double lastWeekVolume = 0;

        for (MuscleGroup mg : MuscleGroup.values()) {
            Double vol = workoutSetRepository.findMonthlyVolumeByUserAndMuscleGroup(userId, mg, start, end);
            if (vol != null) thisWeekVolume += vol;

            Double prevVol = workoutSetRepository.findMonthlyVolumeByUserAndMuscleGroup(userId, mg, prevStart, prevEnd);
            if (prevVol != null) lastWeekVolume += prevVol;
        }

        double volumeChangePercent = lastWeekVolume > 0
                ? ((thisWeekVolume - lastWeekVolume) / lastWeekVolume) * 100
                : 0;

        List<MuscleDistributionDTO> distribution = new ArrayList<>();
        double totalVol = thisWeekVolume;
        for (MuscleGroup mg : MuscleGroup.values()) {
            Double vol = workoutSetRepository.findMonthlyVolumeByUserAndMuscleGroup(userId, mg, start, end);
            double v = vol != null ? vol : 0;
            if (v > 0) {
                distribution.add(MuscleDistributionDTO.builder()
                        .muscleGroup(mg.name())
                        .volume(v)
                        .percentage(totalVol > 0 ? Math.round((v / totalVol) * 1000.0) / 10.0 : 0)
                        .build());
            }
        }

        int currentStreak = streakService.getStreak(userId).getCurrentStreak();

        return WeeklySummaryDTO.builder()
                .totalWorkouts(totalWorkouts)
                .totalVolume(thisWeekVolume)
                .newPRs(List.of())
                .muscleDistribution(distribution)
                .volumeChangePercent(Math.round(volumeChangePercent * 10.0) / 10.0)
                .currentStreak(currentStreak)
                .build();
    }
}
