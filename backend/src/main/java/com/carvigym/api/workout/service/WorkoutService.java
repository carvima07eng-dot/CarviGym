package com.carvigym.api.workout.service;

import com.carvigym.api.boss.dto.BossHitDTO;
import com.carvigym.api.boss.service.BossFightService;
import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.common.util.OneRMCalculator;
import com.carvigym.api.common.util.PaginationUtils;
import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.repository.ExerciseRepository;
import com.carvigym.api.gamification.service.BadgeService;
import com.carvigym.api.gamification.service.ChallengeService;
import com.carvigym.api.gamification.service.StreakService;
import com.carvigym.api.live.dto.LiveUpdateDTO;
import com.carvigym.api.live.service.LiveWorkoutService;
import com.carvigym.api.organization.repository.OrganizationMemberRepository;
import com.carvigym.api.program.service.ProgramService;
import com.carvigym.api.progress.dto.LevelDTO;
import com.carvigym.api.progress.dto.XpAwardDTO;
import com.carvigym.api.progress.dto.XpItemDTO;
import com.carvigym.api.progress.service.ProgressService;
import com.carvigym.api.ranking.service.RankingService;
import com.carvigym.api.routine.entity.Routine;
import com.carvigym.api.routine.repository.RoutineRepository;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.workout.dto.*;
import com.carvigym.api.workout.entity.Workout;
import com.carvigym.api.workout.entity.WorkoutSet;
import com.carvigym.api.workout.repository.WorkoutRepository;
import com.carvigym.api.workout.repository.WorkoutSetRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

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
    private final BossFightService bossFightService;
    private final RoutineRepository routineRepository;
    private final OrganizationMemberRepository organizationMemberRepository;
    private final ProgramService programService;

    @Transactional
    public WorkoutDTO startWorkout(User user, WorkoutCreateRequest request) {
        workoutRepository.findActiveWorkout(user.getId()).ifPresent(w -> {
            throw new BadRequestException("Ya tienes un entrenamiento activo. Finalízalo antes de empezar otro.");
        });

        Routine routine = null;
        if (request != null && request.getRoutineId() != null) {
            routine = routineRepository.findById(request.getRoutineId())
                    .orElseThrow(() -> new ResourceNotFoundException("Rutina no encontrada"));
            boolean allowed = routine.getCreator().getId().equals(user.getId())
                    || Boolean.TRUE.equals(routine.getIsPublic())
                    || (Boolean.TRUE.equals(routine.getIsClubTemplate()) && routine.getOrganization() != null
                    && organizationMemberRepository.existsByOrganizationIdAndUserId(
                    routine.getOrganization().getId(), user.getId()));
            if (!allowed) {
                throw new ForbiddenException("No tienes acceso a esta rutina");
            }
        }

        Workout workout = Workout.builder()
                .user(user)
                .routine(routine)
                .startedAt(LocalDateTime.now())
                .notes(request != null ? request.getNotes() : null)
                .isLive(request != null && Boolean.TRUE.equals(request.getIsLive()))
                .totalVolume(0.0)
                .build();

        workout = workoutRepository.save(workout);
        return toDTO(workout);
    }

    @Transactional
    public WorkoutDTO finishWorkout(Long workoutId, User user) {
        return finishWorkout(workoutId, user, null);
    }

    @Transactional
    public WorkoutDTO finishWorkout(Long workoutId, User user, String notes) {
        Workout workout = getWorkoutForUserForUpdate(workoutId, user.getId());

        if (workout.getFinishedAt() != null) {
            throw new BadRequestException("Este entrenamiento ya está finalizado");
        }
        if (workout.getSets().isEmpty()) {
            throw new BadRequestException("Registra al menos una serie antes de terminar");
        }

        boolean wasLive = Boolean.TRUE.equals(workout.getIsLive());
        workout.setFinishedAt(LocalDateTime.now());
        if (notes != null) {
            workout.setNotes(notes.trim());
        }

        long durationSeconds = Math.max(0, java.time.Duration.between(workout.getStartedAt(), workout.getFinishedAt()).getSeconds());
        workout.setDurationMinutes((int) (durationSeconds / 60));

        double totalVolume = workout.getSets().stream()
                .mapToDouble(s -> s.getWeight() * s.getReps())
                .sum();
        workout.setTotalVolume(totalVolume);
        workout.setIsLive(false);

        workout = workoutRepository.saveAndFlush(workout);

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
        // Global lock order: Workout -> TrainingProgram -> ChallengeParticipant -> UserProgress -> BossFight
        ProgramService.AutoCompleteOutcome programMarked = programService.lockAndMarkNextMatchingDayForWorkout(user, workout);
        challengeService.updateProgressForWorkout(user.getId(), workout);
        // After the streak update so this workout already counts towards the multiplier
        int prCount = progressService.countRecords(workout);
        XpAwardDTO xpAward = progressService.awardWorkout(workout, newBadges, prCount);

        if (programMarked.dayCompleted()) {
            ProgramService.AutoCompleteOutcome programAward = programService.awardProgramMilestoneXp(user, programMarked);
            int programXp = programAward.totalXp();
            if (programXp > 0 && xpAward != null) {
                List<XpItemDTO> updatedItems = new java.util.ArrayList<>(xpAward.getItems());
                if (programAward.dayXp() > 0) {
                    updatedItems.add(new XpItemDTO("Sesión de mesociclo completada", programAward.dayXp()));
                }
                if (programAward.completionXp() > 0) {
                    updatedItems.add(new XpItemDTO("Mesociclo completado", programAward.completionXp()));
                }
                long updatedTotalXp = xpAward.getLevel().getTotalXp() + programXp;
                LevelDTO updatedLevel = ProgressService.levelOf(updatedTotalXp);
                xpAward = XpAwardDTO.builder()
                        .total(xpAward.getTotal() + programXp)
                        .multiplier(xpAward.getMultiplier())
                        .items(updatedItems)
                        .levelBefore(xpAward.getLevelBefore())
                        .levelAfter(updatedLevel.getLevel())
                        .level(updatedLevel)
                        .league(xpAward.getLeague())
                        .build();
            }
        }

        BossHitDTO bossHit = bossFightService.applyWorkoutDamage(workout, prCount);

        if (bossHit != null && bossHit.isJustDefeated() && bossHit.getRewardXp() > 0 && xpAward != null) {
            List<XpItemDTO> updatedItems = new java.util.ArrayList<>(xpAward.getItems());
            updatedItems.add(new XpItemDTO("Boss semanal derrotado", bossHit.getRewardXp()));
            long updatedTotalXp = xpAward.getLevel().getTotalXp() + bossHit.getRewardXp();
            LevelDTO updatedLevel = ProgressService.levelOf(updatedTotalXp);
            xpAward = XpAwardDTO.builder()
                    .total(xpAward.getTotal() + bossHit.getRewardXp())
                    .multiplier(xpAward.getMultiplier())
                    .items(updatedItems)
                    .levelBefore(xpAward.getLevelBefore())
                    .levelAfter(updatedLevel.getLevel())
                    .level(updatedLevel)
                    .league(xpAward.getLeague())
                    .build();
        }

        if (wasLive) {
            Long userId = user.getId();
            LiveUpdateDTO update = liveWorkoutService.buildWorkoutFinishedUpdate(workout, user);
            runAfterCommit(() -> liveWorkoutService.sendUpdate(userId, update));
        }

        WorkoutDTO dto = toDTO(workout);
        dto.setXpAward(xpAward);
        dto.setBossHit(bossHit);
        return dto;
    }

    @Transactional
    public WorkoutSetDTO addSet(Long workoutId, WorkoutSetCreateRequest request, User user) {
        Workout workout = getWorkoutForUserForUpdate(workoutId, user.getId());

        if (workout.getFinishedAt() != null) {
            throw new BadRequestException("No se pueden añadir sets a un entrenamiento finalizado");
        }
        if (request.getWeight() == null || !Double.isFinite(request.getWeight())) {
            throw new BadRequestException("El peso debe ser un número válido");
        }
        if (request.getAvgVelocity() != null && !Double.isFinite(request.getAvgVelocity())) {
            throw new BadRequestException("La velocidad media debe ser un número válido");
        }

        Exercise exercise = exerciseRepository.findById(request.getExerciseId())
                .orElseThrow(() -> new ResourceNotFoundException("Ejercicio no encontrado"));
        if (!Boolean.TRUE.equals(exercise.getIsDefault())
                && (exercise.getCreatedBy() == null || !exercise.getCreatedBy().getId().equals(user.getId()))) {
            throw new ForbiddenException("No tienes acceso a este ejercicio");
        }

        int setNumber = workout.getSets().stream()
                .filter(s -> s.getExercise().getId().equals(exercise.getId()))
                .mapToInt(WorkoutSet::getSetNumber)
                .max()
                .orElse(0) + 1;

        double estimated1RM = OneRMCalculator.calculate(request.getWeight(), request.getReps());
        boolean verified = request.getFormScore() != null && request.getFormScore() >= 85;
        String feedback = request.getFormFeedback() != null && !request.getFormFeedback().isBlank()
                ? request.getFormFeedback().trim()
                : null;

        WorkoutSet workoutSet = WorkoutSet.builder()
                .workout(workout)
                .exercise(exercise)
                .setNumber(setNumber)
                .weight(request.getWeight())
                .reps(request.getReps())
                .rpe(request.getRpe())
                .estimated1RM(estimated1RM)
                .formScore(request.getFormScore())
                .verified(verified)
                .avgVelocity(request.getAvgVelocity())
                .formFeedback(feedback)
                .completedAt(LocalDateTime.now())
                .build();

        workoutSet = workoutSetRepository.save(workoutSet);
        workout.getSets().add(workoutSet);
        double currentVolume = workout.getTotalVolume() != null ? workout.getTotalVolume() : 0.0;
        workout.setTotalVolume(currentVolume + (workoutSet.getWeight() * workoutSet.getReps()));
        workoutRepository.save(workout);

        if (Boolean.TRUE.equals(workout.getIsLive())) {
            Long userId = user.getId();
            LiveUpdateDTO update = liveWorkoutService.buildSetAddedUpdate(workout, workoutSet, user);
            runAfterCommit(() -> liveWorkoutService.sendUpdate(userId, update));
        }

        return toSetDTO(workoutSet);
    }

    @Transactional
    public void discardWorkout(Long workoutId, User user) {
        Workout workout = getWorkoutForUserForUpdate(workoutId, user.getId());
        if (workout.getFinishedAt() != null) {
            throw new BadRequestException("No se puede descartar un entrenamiento finalizado");
        }
        boolean wasLive = Boolean.TRUE.equals(workout.getIsLive());
        LiveUpdateDTO update = wasLive ? liveWorkoutService.buildWorkoutFinishedUpdate(workout, user) : null;
        workoutRepository.delete(workout);
        if (update != null) {
            Long userId = user.getId();
            runAfterCommit(() -> liveWorkoutService.sendUpdate(userId, update));
        }
    }

    @Transactional
    public void deleteSet(Long workoutId, Long setId, User user) {
        Workout workout = getWorkoutForUserForUpdate(workoutId, user.getId());

        if (workout.getFinishedAt() != null) {
            throw new BadRequestException("No se pueden eliminar sets de un entrenamiento finalizado");
        }

        WorkoutSet set = workoutSetRepository.findById(setId)
                .orElseThrow(() -> new ResourceNotFoundException("Set no encontrado"));

        if (!set.getWorkout().getId().equals(workoutId)) {
            throw new BadRequestException("El set no pertenece a este entrenamiento");
        }

        double setVolume = set.getWeight() * set.getReps();
        workout.getSets().removeIf(s -> s.getId().equals(setId));
        double currentVolume = workout.getTotalVolume() != null ? workout.getTotalVolume() : 0.0;
        workout.setTotalVolume(Math.max(0.0, currentVolume - setVolume));
        workoutSetRepository.delete(set);
        workoutRepository.save(workout);
    }

    @Transactional(readOnly = true)
    public PagedResponse<WorkoutSummaryDTO> getWorkoutHistory(Long userId, int page, int size) {
        Page<Workout> workouts = workoutRepository.findCompletedByUserId(userId, PaginationUtils.of(page, size));

        List<WorkoutSummaryDTO> content = workouts.getContent().stream()
                .map(this::toSummaryDTO)
                .collect(Collectors.toList());

        return new PagedResponse<>(content, workouts.getNumber(), workouts.getSize(),
                workouts.getTotalElements(), workouts.getTotalPages(), workouts.isLast());
    }

    @Transactional(readOnly = true)
    public WorkoutDTO getWorkout(Long workoutId, User user) {
        Workout workout = getWorkoutForUser(workoutId, user.getId());
        return toDTO(workout);
    }

    @Transactional(readOnly = true)
    public java.util.Optional<WorkoutDTO> getActiveWorkout(User user) {
        return workoutRepository.findActiveWorkout(user.getId()).map(this::toDTO);
    }

    @Transactional(readOnly = true)
    public WorkoutDTO getTodayWorkout(User user) {
        LocalDate today = LocalDate.now();
        LocalDateTime start = today.atStartOfDay();
        LocalDateTime end = today.atTime(LocalTime.of(23, 59, 59, 999_000_000));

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
            throw new ForbiddenException("No tienes acceso a este entrenamiento");
        }

        return workout;
    }

    private Workout getWorkoutForUserForUpdate(Long workoutId, Long userId) {
        Workout workout = workoutRepository.findByIdForUpdate(workoutId)
                .orElseThrow(() -> new ResourceNotFoundException("Entrenamiento no encontrado"));

        if (!workout.getUser().getId().equals(userId)) {
            throw new ForbiddenException("No tienes acceso a este entrenamiento");
        }

        return workout;
    }

    private void runAfterCommit(Runnable action) {
        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                @Override
                public void afterCommit() {
                    action.run();
                }
            });
        } else {
            action.run();
        }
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
                .routineId(workout.getRoutine() != null ? workout.getRoutine().getId() : null)
                .routineName(workout.getRoutine() != null ? workout.getRoutine().getName() : null)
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
                .formScore(set.getFormScore())
                .verified(Boolean.TRUE.equals(set.getVerified()))
                .avgVelocity(set.getAvgVelocity())
                .formFeedback(set.getFormFeedback())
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
                .routineId(workout.getRoutine() != null ? workout.getRoutine().getId() : null)
                .routineName(workout.getRoutine() != null ? workout.getRoutine().getName() : null)
                .build();
    }
}
