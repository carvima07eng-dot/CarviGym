package com.carvigym.api.stats.service;

import com.carvigym.api.common.exception.ResourceNotFoundException;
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
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.time.temporal.WeekFields;
import java.util.*;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
@Transactional(readOnly = true)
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
        LocalDate now = LocalDate.now();
        DateTimeFormatter formatter = DateTimeFormatter.ofPattern("dd/MM");
        LocalDate firstWeekStart = now.minusWeeks(11).with(WeekFields.ISO.dayOfWeek(), 1);
        LocalDate lastWeekEnd = now.with(WeekFields.ISO.dayOfWeek(), 1).plusDays(7);

        Map<LocalDate, Double> volumeByWeek = new LinkedHashMap<>();
        for (int i = 11; i >= 0; i--) {
            LocalDate weekStart = now.minusWeeks(i).with(WeekFields.ISO.dayOfWeek(), 1);
            volumeByWeek.put(weekStart, 0.0);
        }

        List<Object[]> rows = workoutSetRepository.findCompletedSetVolumesBetween(
                userId, firstWeekStart.atStartOfDay(), lastWeekEnd.atStartOfDay());
        for (Object[] row : rows) {
            LocalDateTime completedAt = (LocalDateTime) row[0];
            double vol = row[1] != null ? ((Number) row[1]).doubleValue() : 0.0;
            if (completedAt != null) {
                LocalDate weekStart = completedAt.toLocalDate().with(WeekFields.ISO.dayOfWeek(), 1);
                if (volumeByWeek.containsKey(weekStart)) {
                    volumeByWeek.merge(weekStart, vol, Double::sum);
                }
            }
        }

        List<VolumeDataDTO> result = new ArrayList<>(volumeByWeek.size());
        for (Map.Entry<LocalDate, Double> entry : volumeByWeek.entrySet()) {
            LocalDate weekStart = entry.getKey();
            LocalDate weekEnd = weekStart.plusDays(6);
            result.add(VolumeDataDTO.builder()
                    .weekLabel(weekStart.format(formatter) + " - " + weekEnd.format(formatter))
                    .totalVolume(entry.getValue())
                    .build());
        }
        return result;
    }

    public List<MuscleDistributionDTO> getMuscleDistribution(Long userId) {
        LocalDateTime start = LocalDate.now().minusMonths(1).atStartOfDay();
        LocalDateTime end = LocalDateTime.now();

        List<Object[]> rows = workoutSetRepository.findVolumeByMuscleGroupBetween(userId, start, end);
        double total = 0;
        Map<MuscleGroup, Double> volumes = new LinkedHashMap<>();
        for (Object[] row : rows) {
            MuscleGroup mg = (MuscleGroup) row[0];
            double v = row[1] != null ? ((Number) row[1]).doubleValue() : 0.0;
            if (v > 0) {
                volumes.put(mg, v);
                total += v;
            }
        }

        List<MuscleDistributionDTO> result = new ArrayList<>();
        for (Map.Entry<MuscleGroup, Double> entry : volumes.entrySet()) {
            double pct = total > 0 ? (entry.getValue() / total) * 100 : 0;
            result.add(MuscleDistributionDTO.builder()
                    .muscleGroup(entry.getKey().name())
                    .volume(entry.getValue())
                    .percentage(Math.round(pct * 10.0) / 10.0)
                    .build());
        }

        result.sort((a, b) -> Double.compare(b.getVolume(), a.getVolume()));
        return result;
    }

    public List<PersonalRecordDTO> getPersonalRecords(Long userId) {
        return getPersonalRecords(userId, false);
    }

    public List<PersonalRecordDTO> getPersonalRecords(Long userId, boolean defaultExercisesOnly) {
        Map<Long, WorkoutSet> bestByExercise = new LinkedHashMap<>();
        Map<Long, Integer> bestFormByExercise = new HashMap<>();
        for (WorkoutSet ws : workoutSetRepository.findFinishedSetsOrderedByBest1RM(userId)) {
            if (defaultExercisesOnly && !Boolean.TRUE.equals(ws.getExercise().getIsDefault())) {
                continue;
            }
            Long exerciseId = ws.getExercise().getId();
            bestByExercise.putIfAbsent(exerciseId, ws);
            if (ws.getFormScore() != null) {
                bestFormByExercise.merge(exerciseId, ws.getFormScore(), Math::max);
            }
        }
        return bestByExercise.values().stream()
                .map(ws -> PersonalRecordDTO.builder()
                        .exerciseId(ws.getExercise().getId())
                        .exerciseName(ws.getExercise().getName())
                        .muscleGroup(ws.getExercise().getMuscleGroup().name())
                        .best1RM(ws.getEstimated1RM())
                        .maxWeight(ws.getWeight())
                        .maxReps(ws.getReps())
                        .verified(Boolean.TRUE.equals(ws.getVerified()))
                        .bestFormScore(bestFormByExercise.get(ws.getExercise().getId()))
                        .build())
                .collect(Collectors.toList());
    }

    public ComparisonDTO compareWithUser(Long myId, Long otherUserId) {
        User other = userRepository.findById(otherUserId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));

        long totalWorkouts = workoutRepository.countCompletedByUserId(otherUserId);
        List<UserRankDTO> ranks = rankingService.getMyRanks(otherUserId);
        List<PersonalRecordDTO> prs = getPersonalRecords(otherUserId, !otherUserId.equals(myId));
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
