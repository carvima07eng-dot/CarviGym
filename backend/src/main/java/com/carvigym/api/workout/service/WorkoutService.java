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
import com.carvigym.api.exercise.entity.MuscleGroup;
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
import com.carvigym.api.workout.entity.SetType;
import com.carvigym.api.workout.entity.Workout;
import com.carvigym.api.workout.entity.WorkoutSet;
import com.carvigym.api.workout.repository.ExerciseHistoryRepository;
import com.carvigym.api.workout.repository.WorkoutRepository;
import com.carvigym.api.workout.repository.WorkoutSetRepository;
import com.carvigym.api.workout.repository.WorkoutSetOperations;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.*;
import java.util.Locale;
import java.util.regex.Pattern;
import java.util.stream.Collectors;
import java.util.function.Function;

@Service
@RequiredArgsConstructor
public class WorkoutService {

    public static final int MAX_SETS_PER_WORKOUT = 80;
    public static final int MAX_HISTORY_BATCH_EXERCISES = 50;
    private static final Pattern SUPERSET_GROUP_PATTERN = Pattern.compile("^[A-Z]$");

    private final WorkoutRepository workoutRepository;
    private final WorkoutSetRepository workoutSetRepository;
    private final WorkoutSetOperations setOperations;
    private final ExerciseHistoryRepository exerciseHistoryRepository;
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
            boolean isClubTemplate = Boolean.TRUE.equals(routine.getIsClubTemplate()) && routine.getOrganization() != null;
            boolean allowed = (!isClubTemplate && routine.getCreator().getId().equals(user.getId()))
                    || Boolean.TRUE.equals(routine.getIsPublic())
                    || (isClubTemplate
                    && organizationMemberRepository.existsByOrganizationIdAndUserId(
                    routine.getOrganization().getId(), user.getId()));
            if (!allowed) {
                throw new ForbiddenException("No tienes acceso a esta rutina");
            }
        }

        String notes = request != null ? normalizeNotes(request.getNotes(), 500) : null;
        Workout workout = Workout.builder()
                .user(user)
                .routine(routine)
                .startedAt(LocalDateTime.now())
                .notes(notes)
                .isLive(request != null && Boolean.TRUE.equals(request.getIsLive()))
                .totalVolume(0.0)
                .build();

        try {
            workout = workoutRepository.saveAndFlush(workout);
        } catch (DataIntegrityViolationException e) {
            if (isActiveWorkoutConflict(e)) {
                throw new BadRequestException("Ya tienes un entrenamiento activo. Finalízalo antes de empezar otro.");
            }
            throw e;
        }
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
        boolean hasWorkingSet = workout.getSets().stream().anyMatch(WorkoutSet::isWorkingSet);
        if (!hasWorkingSet) {
            throw new BadRequestException("Registra al menos una serie efectiva antes de terminar");
        }

        boolean wasLive = Boolean.TRUE.equals(workout.getIsLive());
        workout.setFinishedAt(LocalDateTime.now());
        if (notes != null) {
            workout.setNotes(normalizeNotes(notes, 500));
        }

        long durationSeconds = Math.max(0, java.time.Duration.between(workout.getStartedAt(), workout.getFinishedAt()).getSeconds());
        workout.setDurationMinutes((int) (durationSeconds / 60));

        double totalVolume = computeWorkingVolume(workout.getSets());
        workout.setTotalVolume(totalVolume);
        workout.setIsLive(false);

        workout = workoutRepository.saveAndFlush(workout);

        streakService.updateStreak(user.getId());

        List<MuscleGroup> muscleGroups = workout.getSets().stream()
                .filter(WorkoutSet::isWorkingSet)
                .map(s -> s.getExercise().getMuscleGroup())
                .distinct()
                .sorted(Comparator.comparing(Enum::name))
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
                List<XpItemDTO> updatedItems = new ArrayList<>(xpAward.getItems());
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
            List<XpItemDTO> updatedItems = new ArrayList<>(xpAward.getItems());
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

        if (request.getOperationId() != null) {
            Optional<Long> previous = setOperations.lookup(workoutId, request);
            if (previous.isPresent()) {
                return toSetDTO(workoutSetRepository.findById(previous.get())
                        .orElseThrow(() -> new ResourceNotFoundException("Serie no encontrada")));
            }
        }

        if (workout.getFinishedAt() != null) {
            throw new BadRequestException("No se pueden añadir sets a un entrenamiento finalizado");
        }
        if (workout.getSets().size() >= MAX_SETS_PER_WORKOUT) {
            throw new BadRequestException("Has alcanzado el límite máximo de " + MAX_SETS_PER_WORKOUT + " series por entrenamiento");
        }
        if (request.getWeight() == null || !Double.isFinite(request.getWeight())) {
            throw new BadRequestException("El peso debe ser un número válido");
        }
        if (request.getAvgVelocity() != null && !Double.isFinite(request.getAvgVelocity())) {
            throw new BadRequestException("La velocidad media debe ser un número válido");
        }
        validateRpe(request.getRpe());
        String supersetGroup = normalizeSupersetGroup(request.getSupersetGroup());
        String setNotes = normalizeNotes(request.getNotes(), 255);

        Exercise exercise = exerciseRepository.findById(request.getExerciseId())
                .orElseThrow(() -> new ResourceNotFoundException("Ejercicio no encontrado"));
        if (Boolean.TRUE.equals(exercise.getArchived())) {
            throw new BadRequestException("Este ejercicio ha sido archivado");
        }
        if (!Boolean.TRUE.equals(exercise.getIsDefault())
                && (exercise.getCreatedBy() == null || !exercise.getCreatedBy().getId().equals(user.getId()))) {
            throw new ForbiddenException("No tienes acceso a este ejercicio");
        }

        int setNumber = workout.getSets().stream()
                .filter(s -> s.getExercise().getId().equals(exercise.getId()))
                .mapToInt(WorkoutSet::getSetNumber)
                .max()
                .orElse(0) + 1;

        SetType setType = request.getSetType() != null ? request.getSetType() : SetType.NORMAL;
        Double estimated1RM = setType.isWorkingSet()
                ? OneRMCalculator.calculate(request.getWeight(), request.getReps())
                : null;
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
                .setType(setType)
                .supersetGroup(supersetGroup)
                .notes(setNotes)
                .estimated1RM(estimated1RM)
                .formScore(request.getFormScore())
                .verified(verified)
                .avgVelocity(request.getAvgVelocity())
                .formFeedback(feedback)
                .completedAt(LocalDateTime.now())
                .build();

        workoutSet = workoutSetRepository.save(workoutSet);
        if (request.getOperationId() != null) {
            setOperations.record(workoutId, request, workoutSet.getId());
        }
        workout.getSets().add(workoutSet);
        workout.setTotalVolume(computeWorkingVolume(workout.getSets()));
        workoutRepository.save(workout);

        if (Boolean.TRUE.equals(workout.getIsLive())) {
            Long userId = user.getId();
            LiveUpdateDTO update = liveWorkoutService.buildSetAddedUpdate(workout, workoutSet, user);
            runAfterCommit(() -> liveWorkoutService.sendUpdate(userId, update));
        }

        return toSetDTO(workoutSet);
    }

    @Transactional
    public WorkoutSetDTO updateSet(Long workoutId, Long setId, WorkoutSetUpdateRequest request, User user) {
        Workout workout = getWorkoutForUserForUpdate(workoutId, user.getId());

        if (workout.getFinishedAt() != null) {
            throw new BadRequestException("No se pueden editar sets de un entrenamiento finalizado");
        }

        WorkoutSet set = workoutSetRepository.findById(setId)
                .orElseThrow(() -> new ResourceNotFoundException("Set no encontrado"));
        if (!set.getWorkout().getId().equals(workoutId)) {
            throw new BadRequestException("El set no pertenece a este entrenamiento");
        }

        if (request.getWeight() != null) {
            if (!Double.isFinite(request.getWeight()) || request.getWeight() < 0.0 || request.getWeight() > 600.0) {
                throw new BadRequestException("El peso debe estar entre 0 y 600 kg");
            }
            set.setWeight(request.getWeight());
        }
        if (request.getReps() != null) {
            if (request.getReps() < 1 || request.getReps() > 200) {
                throw new BadRequestException("Las repeticiones deben estar entre 1 y 200");
            }
            set.setReps(request.getReps());
        }
        if (request.getAvgVelocity() != null) {
            if (!Double.isFinite(request.getAvgVelocity()) || request.getAvgVelocity() < 0.0 || request.getAvgVelocity() > 10.0) {
                throw new BadRequestException("La velocidad media debe ser un número válido");
            }
            set.setAvgVelocity(request.getAvgVelocity());
        }
        if (request.isRpeSpecified()) {
            validateRpe(request.getRpe());
            set.setRpe(request.getRpe());
        }

        if (request.getSetType() != null) {
            set.setSetType(request.getSetType());
        }
        if (request.isSupersetGroupSpecified()) {
            set.setSupersetGroup(normalizeSupersetGroup(request.getSupersetGroup()));
        }
        if (request.isNotesSpecified()) {
            set.setNotes(normalizeNotes(request.getNotes(), 255));
        }

        if (request.getFormScore() != null) {
            set.setFormScore(request.getFormScore());
            set.setVerified(request.getFormScore() >= 85);
        }
        if (request.isFormFeedbackSpecified()) {
            set.setFormFeedback(request.getFormFeedback() == null || request.getFormFeedback().isBlank()
                    ? null : request.getFormFeedback().trim());
        }

        set.setEstimated1RM(set.isWorkingSet()
                ? OneRMCalculator.calculate(set.getWeight(), set.getReps())
                : null);

        renumberExerciseSets(workout, set.getExercise().getId());
        workout.setTotalVolume(computeWorkingVolume(workout.getSets()));
        set = workoutSetRepository.saveAndFlush(set);
        workoutRepository.save(workout);

        if (Boolean.TRUE.equals(workout.getIsLive())) {
            Long userId = user.getId();
            LiveUpdateDTO update = liveWorkoutService.buildSetUpdatedUpdate(workout, set, user);
            runAfterCommit(() -> liveWorkoutService.sendUpdate(userId, update));
        }

        return toSetDTO(set);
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

        Long exerciseId = set.getExercise().getId();
        boolean wasLive = Boolean.TRUE.equals(workout.getIsLive());
        workout.getSets().removeIf(s -> s.getId().equals(setId));
        workoutSetRepository.delete(set);
        renumberExerciseSets(workout, exerciseId);
        workout.setTotalVolume(computeWorkingVolume(workout.getSets()));
        workoutRepository.save(workout);

        if (wasLive) {
            Long userId = user.getId();
            LiveUpdateDTO update = liveWorkoutService.buildSetDeletedUpdate(workout, set, user);
            runAfterCommit(() -> liveWorkoutService.sendUpdate(userId, update));
        }
    }

    @Transactional(readOnly = true)
    public PagedResponse<WorkoutSummaryDTO> getWorkoutHistory(Long userId, int page, int size) {
        Page<Workout> workouts = workoutRepository.findCompletedByUserId(userId, PaginationUtils.of(page, size));
        List<Workout> items = workouts.getContent();

        Map<Long, int[]> statsByWorkout = new HashMap<>();
        if (!items.isEmpty()) {
            List<Long> ids = items.stream().map(Workout::getId).toList();
            for (Object[] row : workoutSetRepository.summarizeByWorkoutIds(ids)) {
                long wid = ((Number) row[0]).longValue();
                int working = row[1] != null ? ((Number) row[1]).intValue() : 0;
                int warmup = row[2] != null ? ((Number) row[2]).intValue() : 0;
                int exercises = row[3] != null ? ((Number) row[3]).intValue() : 0;
                statsByWorkout.put(wid, new int[]{working, warmup, exercises});
            }
        }

        List<WorkoutSummaryDTO> content = items.stream()
                .map(w -> {
                    int[] counts = statsByWorkout.getOrDefault(w.getId(), new int[]{0, 0, 0});
                    return WorkoutSummaryDTO.builder()
                            .id(w.getId())
                            .startedAt(w.getStartedAt())
                            .finishedAt(w.getFinishedAt())
                            .durationMinutes(w.getDurationMinutes())
                            .totalVolume(w.getTotalVolume())
                            .workingSetsCount(counts[0])
                            .warmupSetsCount(counts[1])
                            .totalSets(counts[0] + counts[1])
                            .exerciseCount(counts[2])
                            .routineId(w.getRoutine() != null ? w.getRoutine().getId() : null)
                            .routineName(w.getRoutine() != null ? w.getRoutine().getName() : null)
                            .build();
                })
                .collect(Collectors.toList());

        return new PagedResponse<>(content, workouts.getNumber(), workouts.getSize(),
                workouts.getTotalElements(), workouts.getTotalPages(), workouts.isLast());
    }

    @Transactional(readOnly = true)
    public Map<Long, List<ExerciseSessionHistoryDTO>> getBatchExerciseHistory(Long userId, List<Long> exerciseIds, int sessions) {
        int safeSessions = Math.max(1, Math.min(10, sessions));
        if (exerciseIds == null || exerciseIds.isEmpty()) {
            return Map.of();
        }
        List<Long> uniqueIds = exerciseIds.stream()
                .filter(Objects::nonNull)
                .distinct()
                .toList();
        if (uniqueIds.size() > MAX_HISTORY_BATCH_EXERCISES) {
            throw new BadRequestException("Máximo " + MAX_HISTORY_BATCH_EXERCISES + " ejercicios por consulta de historial");
        }
        if (uniqueIds.isEmpty()) {
            return Map.of();
        }

        Map<Long, Exercise> found = exerciseRepository.findAllById(uniqueIds).stream()
                .collect(Collectors.toMap(Exercise::getId, Function.identity()));
        List<Long> accessibleIds = new java.util.ArrayList<>();
        List<Long> inaccessibleIds = new java.util.ArrayList<>();
        for (Long id : uniqueIds) {
            Exercise exercise = found.get(id);
            if (exercise == null) {
                throw new ResourceNotFoundException("Ejercicio no encontrado");
            }
            boolean isDefault = Boolean.TRUE.equals(exercise.getIsDefault());
            boolean isOwner = exercise.getCreatedBy() != null && exercise.getCreatedBy().getId().equals(userId);
            if (isDefault || isOwner) {
                accessibleIds.add(id);
            } else {
                // Existing but inaccessible custom exercise: return empty history (no data leak).
                inaccessibleIds.add(id);
            }
        }
        Map<Long, List<ExerciseSessionHistoryDTO>> result = new java.util.HashMap<>();
        if (!accessibleIds.isEmpty()) {
            result.putAll(exerciseHistoryRepository.findHistory(userId, accessibleIds, safeSessions));
        }
        for (Long id : inaccessibleIds) {
            result.putIfAbsent(id, List.of());
        }
        return result;
    }

    @Transactional(readOnly = true)
    public List<ExerciseSessionHistoryDTO> getExerciseHistory(Long userId, Long exerciseId, int sessions) {
        Exercise exercise = exerciseRepository.findById(exerciseId)
                .orElseThrow(() -> new ResourceNotFoundException("Ejercicio no encontrado"));
        if (!Boolean.TRUE.equals(exercise.getIsDefault())
                && (exercise.getCreatedBy() == null || !exercise.getCreatedBy().getId().equals(userId))) {
            throw new ForbiddenException("No tienes acceso a este ejercicio");
        }
        return getBatchExerciseHistory(userId, List.of(exerciseId), sessions)
                .getOrDefault(exerciseId, List.of());
    }

    @Transactional(readOnly = true)
    public WorkoutDTO getWorkout(Long workoutId, User user) {
        Workout workout = getWorkoutForUser(workoutId, user.getId());
        return toDTO(workout);
    }

    @Transactional(readOnly = true)
    public Optional<WorkoutDTO> getActiveWorkout(User user) {
        return workoutRepository.findActiveWorkout(user.getId()).map(this::toDTO);
    }

    @Transactional(readOnly = true)
    public WorkoutDTO getTodayWorkout(User user) {
        LocalDate today = LocalDate.now();
        LocalDateTime start = today.atStartOfDay();
        LocalDateTime end = today.plusDays(1).atStartOfDay();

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

    private static void validateRpe(Double rpe) {
        if (rpe == null) return;
        if (!Double.isFinite(rpe) || rpe < 1.0 || rpe > 10.0
                || Math.abs(rpe * 2.0 - Math.round(rpe * 2.0)) >= 1e-6) {
            throw new BadRequestException("El RPE debe estar entre 1.0 y 10.0 en incrementos de 0.5");
        }
    }

    public static String normalizeSupersetGroup(String raw) {
        if (raw == null) return null;
        String trimmed = raw.trim();
        if (trimmed.isEmpty()) return null;
        if (!SUPERSET_GROUP_PATTERN.matcher(trimmed).matches()) {
            throw new BadRequestException("El grupo de superserie debe ser una úúnicas? letra mayúscula (A-Z)");
        }
        return trimmed;
    }

    private static String normalizeNotes(String raw, int maxLen) {
        if (raw == null) return null;
        String trimmed = raw.trim();
        if (trimmed.isEmpty()) return null;
        if (trimmed.length() > maxLen) {
            throw new BadRequestException("Las notas no pueden superar los " + maxLen + " caracteres");
        }
        return trimmed;
    }

    private static double computeWorkingVolume(List<WorkoutSet> sets) {
        return sets.stream()
                .filter(WorkoutSet::isWorkingSet)
                .mapToDouble(s -> {
                    double weight = s.getWeight() != null ? s.getWeight() : 0.0;
                    int reps = s.getReps() != null ? s.getReps() : 0;
                    if (reps <= 0) return 0.0;
                    // Bodyweight (0kg) uses reps as load-equivalent so volume/XP/ghost aren't zero.
                    return weight > 0 ? weight * reps : reps;
                })
                .sum();
    }

    private static void renumberExerciseSets(Workout workout, Long exerciseId) {
        List<WorkoutSet> exSets = workout.getSets().stream()
                .filter(s -> s.getExercise().getId().equals(exerciseId))
                .sorted(Comparator.comparingInt(WorkoutSet::getSetNumber)
                        .thenComparing(WorkoutSet::getCompletedAt, Comparator.nullsLast(Comparator.naturalOrder()))
                        .thenComparing(s -> s.getId() != null ? s.getId() : Long.MAX_VALUE))
                .toList();
        int num = 1;
        for (WorkoutSet s : exSets) {
            s.setSetNumber(num++);
        }
    }


    private boolean isActiveWorkoutConflict(DataIntegrityViolationException e) {
        Throwable current = e;
        while (current != null) {
            String message = current.getMessage();
            if (message != null) {
                String lower = message.toLowerCase(Locale.ROOT);
                if (lower.contains("uq_workouts_one_active_per_user")
                        || (lower.contains("workouts") && lower.contains("user_id") && lower.contains("unique"))) {
                    return true;
                }
            }
            current = current.getCause();
        }
        return false;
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
        int workingSets = (int) workout.getSets().stream().filter(WorkoutSet::isWorkingSet).count();
        int warmupSets = workout.getSets().size() - workingSets;

        return WorkoutDTO.builder()
                .id(workout.getId())
                .userId(workout.getUser().getId())
                .startedAt(workout.getStartedAt())
                .finishedAt(workout.getFinishedAt())
                .notes(workout.getNotes())
                .isLive(workout.getIsLive())
                .durationMinutes(workout.getDurationMinutes())
                .totalVolume(workout.getTotalVolume())
                .workingSetsCount(workingSets)
                .warmupSetsCount(warmupSets)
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
                .setType(set.getSetType() != null ? set.getSetType() : SetType.NORMAL)
                .supersetGroup(set.getSupersetGroup())
                .notes(set.getNotes())
                .estimated1RM(set.getEstimated1RM())
                .formScore(set.getFormScore())
                .verified(Boolean.TRUE.equals(set.getVerified()))
                .avgVelocity(set.getAvgVelocity())
                .formFeedback(set.getFormFeedback())
                .completedAt(set.getCompletedAt())
                .build();
    }
}
