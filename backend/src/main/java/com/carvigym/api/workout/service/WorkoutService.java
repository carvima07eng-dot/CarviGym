package com.carvigym.api.workout.service;

import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.common.util.OneRMCalculator;
import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.repository.ExerciseRepository;
import com.carvigym.api.gamification.service.BadgeService;
import com.carvigym.api.gamification.service.ChallengeService;
import com.carvigym.api.gamification.service.StreakService;
import com.carvigym.api.live.service.LiveWorkoutService;
import com.carvigym.api.progress.dto.XpAwardDTO;
import com.carvigym.api.progress.service.ProgressService;
import com.carvigym.api.ranking.service.RankingService;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.workout.dto.*;
import com.carvigym.api.workout.entity.Workout;
import com.carvigym.api.workout.entity.WorkoutSet;
import com.carvigym.api.workout.repository.WorkoutRepository;
import com.carvigym.api.workout.repository.WorkoutSetRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.LocalTime;
import java.util.List;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class WorkoutService {

    private final WorkoutRepository workoutRepository;
    private final WorkoutSetRepository workoutSetRepository;
    private final ExerciseRepository exerciseRepository;
    private final LiveWorkoutService liveWorkoutService;
    private final StreakService streakService;
    private final BadgeService badgeService;
    private final ChallengeService challengeService;
    private final RankingService rankingService;
    private final ProgressService progressService;

    @Transactional
    public WorkoutDTO startWorkout(User user, WorkoutCreateRequest request) {
        workoutRepository.findActiveWorkout(user.getId()).ifPresent(w -> {
            throw new BadRequestException("Ya tienes un entrenamiento activo. Finalízalo antes de empezar otro.");
        });

        Workout workout = Workout.builder()
                .user(user)
                .startedAt(LocalDateTime.now())
                .notes(request != null ? request.getNotes() : null)
                .isLive(request != null && Boolean.TRUE.equals(request.getIsLive()))
                .build();

        workout = workoutRepository.save(workout);
        return toDTO(workout);
    }

    @Transactional
    public WorkoutDTO finishWorkout(Long workoutId, User user) {
        Workout workout = getWorkoutForUser(workoutId, user.getId());

        if (workout.getFinishedAt() != null) {
            throw new BadRequestException("Este entrenamiento ya está finalizado");
        }
        if (workout.getSets().isEmpty()) {
            throw new BadRequestException("Registra al menos una serie antes de terminar");
        }

        workout.setFinishedAt(LocalDateTime.now());

        long durationSeconds = java.time.Duration.between(workout.getStartedAt(), workout.getFinishedAt()).getSeconds();
        workout.setDurationMinutes((int) (durationSeconds / 60));

        double totalVolume = workout.getSets().stream()
                .mapToDouble(s -> s.getWeight() * s.getReps())
                .sum();
        workout.setTotalVolume(totalVolume);
        workout.setIsLive(false);

        workout = workoutRepository.save(workout);

        streakService.updateStreak(user.getId());

        List<com.carvigym.api.exercise.entity.MuscleGroup> muscleGroups = workout.getSets().stream()
                .map(s -> s.getExercise().getMuscleGroup())
                .distinct()
                .collect(Collectors.toList());
        if (!muscleGroups.isEmpty()) {
            rankingService.recalculateRanks(user.getId(), muscleGroups);
        }

        // After streak and ranks so rank/streak badges see this workout's results
        int newBadges = badgeService.checkAndAwardBadges(user.getId()).size();
        challengeService.updateProgressForWorkout(user.getId(), workout);
        // After the streak update so this workout already counts towards the multiplier
        XpAwardDTO xpAward = progressService.awardWorkout(workout, newBadges);

        liveWorkoutService.broadcastWorkoutFinished(workout);

        WorkoutDTO dto = toDTO(workout);
        dto.setXpAward(xpAward);
        return dto;
    }

    @Transactional
    public WorkoutSetDTO addSet(Long workoutId, WorkoutSetCreateRequest request, User user) {
        Workout workout = getWorkoutForUser(workoutId, user.getId());

        if (workout.getFinishedAt() != null) {
            throw new BadRequestException("No se pueden añadir sets a un entrenamiento finalizado");
        }

        Exercise exercise = exerciseRepository.findById(request.getExerciseId())
                .orElseThrow(() -> new ResourceNotFoundException("Ejercicio no encontrado"));

        int setNumber = (int) workout.getSets().stream()
                .filter(s -> s.getExercise().getId().equals(exercise.getId()))
                .count() + 1;

        double estimated1RM = OneRMCalculator.calculate(request.getWeight(), request.getReps());

        WorkoutSet workoutSet = WorkoutSet.builder()
                .workout(workout)
                .exercise(exercise)
                .setNumber(setNumber)
                .weight(request.getWeight())
                .reps(request.getReps())
                .rpe(request.getRpe())
                .estimated1RM(estimated1RM)
                .completedAt(LocalDateTime.now())
                .build();

        workoutSet = workoutSetRepository.save(workoutSet);

        if (workout.getIsLive()) {
            liveWorkoutService.broadcastSetAdded(workout, workoutSet);
        }

        return toSetDTO(workoutSet);
    }

    @Transactional
    public void discardWorkout(Long workoutId, User user) {
        Workout workout = getWorkoutForUser(workoutId, user.getId());
        if (workout.getFinishedAt() != null) {
            throw new BadRequestException("No se puede descartar un entrenamiento finalizado");
        }
        workoutRepository.delete(workout);
    }

    @Transactional
    public void deleteSet(Long workoutId, Long setId, User user) {
        Workout workout = getWorkoutForUser(workoutId, user.getId());

        if (workout.getFinishedAt() != null) {
            throw new BadRequestException("No se pueden eliminar sets de un entrenamiento finalizado");
        }

        WorkoutSet set = workoutSetRepository.findById(setId)
                .orElseThrow(() -> new ResourceNotFoundException("Set no encontrado"));

        if (!set.getWorkout().getId().equals(workoutId)) {
            throw new BadRequestException("El set no pertenece a este entrenamiento");
        }

        workoutSetRepository.delete(set);
    }

    public PagedResponse<WorkoutSummaryDTO> getWorkoutHistory(Long userId, int page, int size) {
        Page<Workout> workouts = workoutRepository.findCompletedByUserId(userId, PageRequest.of(page, size));

        List<WorkoutSummaryDTO> content = workouts.getContent().stream()
                .map(this::toSummaryDTO)
                .collect(Collectors.toList());

        return new PagedResponse<>(content, workouts.getNumber(), workouts.getSize(),
                workouts.getTotalElements(), workouts.getTotalPages(), workouts.isLast());
    }

    public WorkoutDTO getWorkout(Long workoutId, User user) {
        Workout workout = getWorkoutForUser(workoutId, user.getId());
        return toDTO(workout);
    }

    public java.util.Optional<WorkoutDTO> getActiveWorkout(User user) {
        return workoutRepository.findActiveWorkout(user.getId()).map(this::toDTO);
    }

    public WorkoutDTO getTodayWorkout(User user) {
        LocalDate today = LocalDate.now();
        LocalDateTime start = today.atStartOfDay();
        LocalDateTime end = today.atTime(LocalTime.MAX);

        List<Workout> workouts = workoutRepository.findByUserIdAndDateRange(user.getId(), start, end);
        if (workouts.isEmpty()) {
            return null;
        }
        return toDTO(workouts.get(0));
    }

    private Workout getWorkoutForUser(Long workoutId, Long userId) {
        Workout workout = workoutRepository.findById(workoutId)
                .orElseThrow(() -> new ResourceNotFoundException("Entrenamiento no encontrado"));

        if (!workout.getUser().getId().equals(userId)) {
            throw new BadRequestException("No tienes acceso a este entrenamiento");
        }

        return workout;
    }

    private WorkoutDTO toDTO(Workout workout) {
        List<WorkoutSetDTO> sets = workout.getSets().stream()
                .map(this::toSetDTO)
                .collect(Collectors.toList());

        return WorkoutDTO.builder()
                .id(workout.getId())
                .userId(workout.getUser().getId())
                .startedAt(workout.getStartedAt())
                .finishedAt(workout.getFinishedAt())
                .notes(workout.getNotes())
                .isLive(workout.getIsLive())
                .durationMinutes(workout.getDurationMinutes())
                .totalVolume(workout.getTotalVolume())
                .sets(sets)
                .build();
    }

    private WorkoutSetDTO toSetDTO(WorkoutSet set) {
        return WorkoutSetDTO.builder()
                .id(set.getId())
                .exerciseId(set.getExercise().getId())
                .exerciseName(set.getExercise().getName())
                .muscleGroup(set.getExercise().getMuscleGroup().name())
                .setNumber(set.getSetNumber())
                .weight(set.getWeight())
                .reps(set.getReps())
                .rpe(set.getRpe())
                .estimated1RM(set.getEstimated1RM())
                .completedAt(set.getCompletedAt())
                .build();
    }

    private WorkoutSummaryDTO toSummaryDTO(Workout workout) {
        int exerciseCount = (int) workout.getSets().stream()
                .map(s -> s.getExercise().getId())
                .distinct()
                .count();

        return WorkoutSummaryDTO.builder()
                .id(workout.getId())
                .startedAt(workout.getStartedAt())
                .finishedAt(workout.getFinishedAt())
                .durationMinutes(workout.getDurationMinutes())
                .totalVolume(workout.getTotalVolume())
                .totalSets(workout.getSets().size())
                .exerciseCount(exerciseCount)
                .build();
    }
}
