package com.carvigym.api.stats.service;

import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.exercise.repository.ExerciseRepository;
import com.carvigym.api.ranking.dto.UserRankDTO;
import com.carvigym.api.ranking.service.RankingService;
import com.carvigym.api.stats.dto.*;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.workout.entity.WorkoutSet;
import com.carvigym.api.workout.repository.WorkoutRepository;
import com.carvigym.api.workout.repository.WorkoutSetRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.time.temporal.WeekFields;
import java.util.*;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class StatsService {

    private final WorkoutSetRepository workoutSetRepository;
    private final WorkoutRepository workoutRepository;
    private final ExerciseRepository exerciseRepository;
    private final UserRepository userRepository;
    private final RankingService rankingService;

    public List<ProgressionDataDTO> getProgression(Long userId, Long exerciseId) {
        exerciseRepository.findById(exerciseId)
                .orElseThrow(() -> new ResourceNotFoundException("Ejercicio no encontrado"));

        List<WorkoutSet> sets = workoutSetRepository.findByUserAndExerciseOrderByDate(userId, exerciseId);

        return sets.stream()
                .map(s -> ProgressionDataDTO.builder()
                        .date(s.getCompletedAt())
                        .weight(s.getWeight())
                        .reps(s.getReps())
                        .estimated1RM(s.getEstimated1RM())
                        .build())
                .collect(Collectors.toList());
    }

    public List<VolumeDataDTO> getWeeklyVolume(Long userId) {
        List<VolumeDataDTO> result = new ArrayList<>();
        LocalDate now = LocalDate.now();
        DateTimeFormatter formatter = DateTimeFormatter.ofPattern("dd/MM");

        for (int i = 11; i >= 0; i--) {
            LocalDate weekStart = now.minusWeeks(i).with(WeekFields.ISO.dayOfWeek(), 1);
            LocalDate weekEnd = weekStart.plusDays(7);
            LocalDateTime start = weekStart.atStartOfDay();
            LocalDateTime end = weekEnd.atStartOfDay();

            double totalVolume = 0;
            for (MuscleGroup mg : MuscleGroup.values()) {
                Double vol = workoutSetRepository.findMonthlyVolumeByUserAndMuscleGroup(userId, mg, start, end);
                if (vol != null) totalVolume += vol;
            }

            result.add(VolumeDataDTO.builder()
                    .weekLabel(weekStart.format(formatter) + " - " + weekEnd.minusDays(1).format(formatter))
                    .totalVolume(totalVolume)
                    .build());
        }

        return result;
    }

    public List<MuscleDistributionDTO> getMuscleDistribution(Long userId) {
        LocalDateTime start = LocalDate.now().minusMonths(1).atStartOfDay();
        LocalDateTime end = LocalDateTime.now();

        Map<MuscleGroup, Double> volumes = new LinkedHashMap<>();
        double total = 0;

        for (MuscleGroup mg : MuscleGroup.values()) {
            Double vol = workoutSetRepository.findMonthlyVolumeByUserAndMuscleGroup(userId, mg, start, end);
            double v = vol != null ? vol : 0;
            volumes.put(mg, v);
            total += v;
        }

        List<MuscleDistributionDTO> result = new ArrayList<>();
        for (Map.Entry<MuscleGroup, Double> entry : volumes.entrySet()) {
            double pct = total > 0 ? (entry.getValue() / total) * 100 : 0;
            if (entry.getValue() > 0) {
                result.add(MuscleDistributionDTO.builder()
                        .muscleGroup(entry.getKey().name())
                        .volume(entry.getValue())
                        .percentage(Math.round(pct * 10.0) / 10.0)
                        .build());
            }
        }

        result.sort((a, b) -> Double.compare(b.getVolume(), a.getVolume()));
        return result;
    }

    public List<PersonalRecordDTO> getPersonalRecords(Long userId) {
        List<Exercise> exercises = exerciseRepository.findAll();
        List<PersonalRecordDTO> records = new ArrayList<>();

        for (Exercise exercise : exercises) {
            Double best1RM = workoutSetRepository.findBest1RMByUserAndExercise(userId, exercise.getId());
            if (best1RM != null && best1RM > 0) {
                records.add(PersonalRecordDTO.builder()
                        .exerciseId(exercise.getId())
                        .exerciseName(exercise.getName())
                        .muscleGroup(exercise.getMuscleGroup().name())
                        .best1RM(best1RM)
                        .build());
            }
        }

        records.sort((a, b) -> Double.compare(b.getBest1RM(), a.getBest1RM()));
        return records;
    }

    public ComparisonDTO compareWithUser(Long myId, Long otherUserId) {
        User other = userRepository.findById(otherUserId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));

        long totalWorkouts = workoutRepository.countCompletedByUserId(otherUserId);
        List<UserRankDTO> ranks = rankingService.getMyRanks(otherUserId);
        List<PersonalRecordDTO> prs = getPersonalRecords(otherUserId);
        List<PersonalRecordDTO> topPRs = prs.stream().limit(10).collect(Collectors.toList());

        return ComparisonDTO.builder()
                .userId(other.getId())
                .username(other.getUsername())
                .displayName(other.getDisplayName())
                .totalWorkouts(totalWorkouts)
                .ranks(ranks)
                .topPRs(topPRs)
                .build();
    }
}
