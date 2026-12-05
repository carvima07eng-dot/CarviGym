package com.carvigym.api.program.service;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.entity.ExerciseCategory;
import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.exercise.repository.ExerciseRepository;
import com.carvigym.api.organization.entity.Organization;
import com.carvigym.api.organization.service.OrganizationAccessGuard;
import com.carvigym.api.program.dto.*;
import com.carvigym.api.program.entity.ProgramDay;
import com.carvigym.api.program.entity.ProgramGoal;
import com.carvigym.api.program.entity.TrainingProgram;
import com.carvigym.api.program.repository.ProgramDayRepository;
import com.carvigym.api.program.repository.TrainingProgramRepository;
import com.carvigym.api.progress.service.ProgressService;
import com.carvigym.api.routine.entity.Routine;
import com.carvigym.api.routine.entity.RoutineExercise;
import com.carvigym.api.routine.repository.RoutineRepository;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.workout.entity.Workout;
import com.carvigym.api.workout.repository.WorkoutRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.transaction.support.TransactionTemplate;

import java.text.Normalizer;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.*;
import java.util.concurrent.locks.ReentrantLock;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class ProgramService {

    public static final int XP_PROGRAM_DAY = 30;
    public static final int XP_PROGRAM_COMPLETE = 200;
    private static final int GENERATION_LOCK_STRIPES = 64;

    private final ReentrantLock[] userGenerationLocks = createStripedLocks();

    private final TrainingProgramRepository programRepository;
    private final ProgramDayRepository programDayRepository;
    private final ExerciseRepository exerciseRepository;
    private final RoutineRepository routineRepository;
    private final WorkoutRepository workoutRepository;
    private final UserRepository userRepository;
    private final ProgressService progressService;
    private final PlatformTransactionManager transactionManager;

    private static ReentrantLock[] createStripedLocks() {
        ReentrantLock[] locks = new ReentrantLock[GENERATION_LOCK_STRIPES];
        for (int i = 0; i < locks.length; i++) {
            locks[i] = new ReentrantLock();
        }
        return locks;
    }

    private record SplitSlot(String title, String focusMuscles, List<ExercisePick> picks) {}
    private record ExercisePick(String preferredName, MuscleGroup fallbackMuscle, boolean primaryCompound) {}

    public record AutoCompleteOutcome(
            Long programId,
            Long dayId,
            String dayTitle,
            String programName,
            boolean dayCompleted,
            boolean programCompleted,
            boolean completionXpEligible,
            int dayXp,
            int completionXp) {

        public int totalXp() {
            return dayXp + completionXp;
        }

        public static AutoCompleteOutcome none() {
            return new AutoCompleteOutcome(null, null, null, null, false, false, false, 0, 0);
        }
    }

    /**
     * Self-serve mesocycle generation acquires the per-user lock BEFORE opening the DB transaction so
     * waiting threads never hold a HikariCP connection while blocked on the JVM lock.
     */
    public TrainingProgramDTO generateProgram(User user, GenerateProgramRequest req) {
        ReentrantLock stripeLock = stripeLockFor(user.getId());
        stripeLock.lock();
        try {
            TransactionTemplate tx = new TransactionTemplate(transactionManager);
            tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRED);
            return tx.execute(status -> generateProgramForUserInternal(user, req, null, null));
        } finally {
            stripeLock.unlock();
        }
    }

    @Transactional
    public TrainingProgramDTO generateProgramForUser(User targetUser,
                                                     GenerateProgramRequest req,
                                                     Organization organization,
                                                     User assignedBy) {
        ReentrantLock stripeLock = stripeLockFor(targetUser.getId());
        boolean acquiredHere = !stripeLock.isHeldByCurrentThread();
        boolean unlockOnTxCompletion = false;
        if (acquiredHere) {
            stripeLock.lock();
        }
        try {
            if (acquiredHere && TransactionSynchronizationManager.isSynchronizationActive()) {
                TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                    @Override
                    public void afterCompletion(int status) {
                        stripeLock.unlock();
                    }
                });
                unlockOnTxCompletion = true;
            }
            return generateProgramForUserInternal(targetUser, req, organization, assignedBy);
        } finally {
            if (acquiredHere && !unlockOnTxCompletion) {
                stripeLock.unlock();
            }
        }
    }

    private ReentrantLock stripeLockFor(Long userId) {
        return userGenerationLocks[Math.floorMod(Long.hashCode(userId), GENERATION_LOCK_STRIPES)];
    }

    private TrainingProgramDTO generateProgramForUserInternal(User targetUser,
                                                              GenerateProgramRequest req,
                                                              Organization organization,
                                                              User assignedBy) {
        ProgramGoal goal = req.getGoal();
        if (goal == null) {
            throw new BadRequestException("El objetivo del programa es obligatorio.");
        }
        int durationWeeks = req.getDurationWeeks() != null ? req.getDurationWeeks() : 6;
        int daysPerWeek = req.getDaysPerWeek() != null ? req.getDaysPerWeek() : 4;
        if (durationWeeks < 4 || durationWeeks > 12) {
            throw new BadRequestException("La duración debe estar entre 4 y 12 semanas.");
        }
        if (daysPerWeek < 3 || daysPerWeek > 6) {
            throw new BadRequestException("Los días por semana deben estar entre 3 y 6.");
        }
        boolean includeDeload = req.getIncludeDeloadWeek() == null || Boolean.TRUE.equals(req.getIncludeDeloadWeek());
        String expLevel = normalizeExperience(req.getExperienceLevel() != null
                ? req.getExperienceLevel() : targetUser.getExperienceLevel());

        List<Exercise> catalog = exerciseRepository.findByIsDefaultTrue();
        if (catalog.isEmpty()) {
            throw new BadRequestException("No hay ejercicios del catálogo disponibles para generar el programa.");
        }

        // Load target user WITHOUT `FOR UPDATE` (eliminating PG users FOR UPDATE vs FOR KEY SHARE AB-BA deadlocks)
        User target = userRepository.findById(targetUser.getId())
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado."));

        // Lock existing active programs directly in deterministic id ASC order before deactivating
        List<TrainingProgram> prevActive = programRepository.findActiveByUserIdForUpdate(target.getId());
        if (!prevActive.isEmpty()) {
            prevActive.forEach(p -> p.setActive(false));
            programRepository.saveAllAndFlush(prevActive);
        }

        String splitLabel = splitNameFor(daysPerWeek);
        String programName = req.getName() != null && !req.getName().isBlank()
                ? OrganizationAccessGuard.clamp(req.getName().trim(), 120)
                : OrganizationAccessGuard.clamp("Mesociclo " + goal.getLabelEs() + " · " + splitLabel + " (" + durationWeeks + " sem)", 120);

        String description = req.getDescription() != null && !req.getDescription().isBlank()
                ? OrganizationAccessGuard.clamp(req.getDescription().trim(), 400)
                : buildDefaultDescription(goal, splitLabel, durationWeeks, daysPerWeek, expLevel, includeDeload, req.getCoachNote());

        LocalDate today = LocalDate.now();
        LocalDateTime now = LocalDateTime.now();
        Integer deloadWeek = includeDeload ? durationWeeks : null;

        List<SplitSlot> splitSlots = buildSplitSlots(daysPerWeek);
        Map<String, Exercise> byNormalizedName = new LinkedHashMap<>();
        Map<MuscleGroup, List<Exercise>> byMuscle = new EnumMap<>(MuscleGroup.class);
        for (Exercise e : catalog) {
            byNormalizedName.putIfAbsent(normalizeName(e.getName()), e);
            byMuscle.computeIfAbsent(e.getMuscleGroup(), k -> new ArrayList<>()).add(e);
        }

        // Create one clean linked Routine template per split day for the target user
        List<Routine> slotRoutines = new ArrayList<>(splitSlots.size());
        String coachNote = OrganizationAccessGuard.trimOrNull(req.getCoachNote());
        for (int idx = 0; idx < splitSlots.size(); idx++) {
            SplitSlot slot = splitSlots.get(idx);
            String routineName = OrganizationAccessGuard.clamp(programName + " · D" + (idx + 1) + " " + shortSlotTitle(slot.title()), 120);
            String routineDesc = OrganizationAccessGuard.clamp(
                    "Sesión del mesociclo " + programName + " (" + goal.getLabelEs() + ") · Enfoque: " + slot.focusMuscles(), 500);
            Routine routine = Routine.builder()
                    .creator(target)
                    .name(routineName)
                    .description(routineDesc)
                    .isPublic(false)
                    .isClubTemplate(false)
                    .assignedByUser(assignedBy)
                    .assignedByOrg(organization)
                    .coachNote(coachNote != null ? OrganizationAccessGuard.clamp(coachNote, 400) : null)
                    .targetDaysPerWeek(1)
                    .assignedAt(assignedBy != null ? now : null)
                    .build();

            List<RoutineExercise> routineExercises = buildExercisesForSlot(routine, slot, goal, expLevel, byNormalizedName, byMuscle, catalog);
            routine.setExercises(routineExercises);
            slotRoutines.add(routineRepository.save(routine));
        }

        TrainingProgram program = TrainingProgram.builder()
                .user(target)
                .organization(organization)
                .assignedBy(assignedBy)
                .name(programName)
                .description(description)
                .goal(goal)
                .durationWeeks(durationWeeks)
                .daysPerWeek(daysPerWeek)
                .currentWeek(1)
                .deloadWeek(deloadWeek)
                .active(true)
                .startedAt(today)
                .createdAt(now)
                .build();

        int accumulationWeeks = includeDeload ? Math.max(1, durationWeeks - 1) : durationWeeks;
        List<ProgramDay> days = new ArrayList<>(durationWeeks * daysPerWeek);

        for (int week = 1; week <= durationWeeks; week++) {
            boolean isDeload = includeDeload && week == durationWeeks;
            double rpeTarget = computeWeekRpe(week, accumulationWeeks, isDeload);
            double volMult = computeWeekVolumeMultiplier(week, accumulationWeeks, isDeload);

            for (int dayIdx = 0; dayIdx < splitSlots.size(); dayIdx++) {
                SplitSlot slot = splitSlots.get(dayIdx);
                String dayTitle = isDeload
                        ? OrganizationAccessGuard.clamp(slot.title() + " (Descarga)", 120)
                        : OrganizationAccessGuard.clamp(slot.title(), 120);
                days.add(ProgramDay.builder()
                        .program(program)
                        .weekNumber(week)
                        .dayNumber(dayIdx + 1)
                        .title(dayTitle)
                        .focusMuscles(slot.focusMuscles())
                        .isDeload(isDeload)
                        .intensityRpeTarget(rpeTarget)
                        .volumeMultiplier(volMult)
                        .routine(slotRoutines.get(dayIdx))
                        .build());
            }
        }
        program.setDays(days);
        TrainingProgram saved = programRepository.saveAndFlush(program);
        return toDTO(saved, null);
    }

    @Transactional(readOnly = true)
    public List<TrainingProgramDTO> listPrograms(User user) {
        return programRepository.findByUserIdOrderByActiveDescCreatedAtDesc(user.getId()).stream()
                .map(p -> toDTO(p, null))
                .toList();
    }

    @Transactional(readOnly = true)
    public Optional<TrainingProgramDTO> getActiveProgram(User user) {
        return programRepository.findFirstByUserIdAndActiveTrueOrderByCreatedAtDesc(user.getId())
                .flatMap(p -> programRepository.findWithDetailsById(p.getId()))
                .map(p -> toDTO(p, null));
    }

    @Transactional(readOnly = true)
    public TrainingProgramDTO getProgram(User user, Long programId) {
        TrainingProgram program = programRepository.findWithDetailsById(programId)
                .orElseThrow(() -> new ResourceNotFoundException("Programa de entrenamiento no encontrado."));
        if (!program.getUser().getId().equals(user.getId())) {
            throw new ForbiddenException("No tienes permiso para acceder a este programa.");
        }
        return toDTO(program, null);
    }

    @Transactional
    public TrainingProgramDTO completeProgramDay(User user, Long programId, Long dayId, CompleteProgramDayRequest req) {
        // Strict global lock order: Workout -> TrainingProgram -> UserProgress.
        // Lock the referenced Workout BEFORE TrainingProgram so PostgreSQL FK FOR KEY SHARE never
        // deadlocks against WorkoutService.finishWorkout (which locks Workout -> TrainingProgram).
        Workout linkedWorkout = null;
        if (req != null && req.getWorkoutId() != null) {
            linkedWorkout = workoutRepository.findByIdForUpdate(req.getWorkoutId())
                    .orElseThrow(() -> new ResourceNotFoundException("Entrenamiento no encontrado."));
            if (!linkedWorkout.getUser().getId().equals(user.getId())) {
                throw new ForbiddenException("El entrenamiento indicado no pertenece a tu cuenta.");
            }
            if (programDayRepository.existsByCompletedWorkoutIdAndIdNot(linkedWorkout.getId(), dayId)) {
                throw new BadRequestException("Este entrenamiento ya está vinculado a otra sesión del mesociclo.");
            }
        }

        TrainingProgram program = programRepository.findByIdForUpdate(programId)
                .orElseThrow(() -> new ResourceNotFoundException("Programa de entrenamiento no encontrado."));
        if (!program.getUser().getId().equals(user.getId())) {
            throw new ForbiddenException("No tienes permiso para modificar este programa.");
        }

        ProgramDay day = program.getDays().stream()
                .filter(d -> d.getId().equals(dayId))
                .findFirst()
                .orElseThrow(() -> new ResourceNotFoundException("Sesión del programa no encontrada."));

        if (linkedWorkout != null) {
            if (day.getCompletedWorkout() != null && !day.getCompletedWorkout().getId().equals(linkedWorkout.getId())) {
                throw new BadRequestException("Esta sesión ya tiene otro entrenamiento vinculado.");
            }
            day.setCompletedWorkout(linkedWorkout);
        }

        int xpAwarded = 0;
        LocalDateTime now = LocalDateTime.now();
        boolean dirtyDay = false;
        if (day.getCompletedAt() == null) {
            day.setCompletedAt(now);
            dirtyDay = true;
        }
        if (linkedWorkout != null) {
            dirtyDay = true;
        }
        if (dirtyDay) {
            programDayRepository.saveAndFlush(day);
        }

        // Anti-exploit: award XP_PROGRAM_DAY ONLY when linked to a real finished workout
        Workout effectiveWorkout = day.getCompletedWorkout();
        if (effectiveWorkout != null && effectiveWorkout.getFinishedAt() != null) {
            String dayTag = "[Programa:P" + program.getId() + ":D" + day.getId() + "]";
            xpAwarded += progressService.awardUniqueMilestoneXp(
                    user.getId(),
                    dayTag,
                    XP_PROGRAM_DAY,
                    dayTag + " Sesión completada: " + day.getTitle());
        }

        Optional<Integer> lowestIncompleteWeek = program.getDays().stream()
                .filter(d -> d.getCompletedAt() == null)
                .map(ProgramDay::getWeekNumber)
                .min(Integer::compareTo);

        if (lowestIncompleteWeek.isEmpty()) {
            program.setCurrentWeek(program.getDurationWeeks());
            if (program.getCompletedAt() == null) {
                program.setCompletedAt(now);
            }
            // Anti-exploit: award XP_PROGRAM_COMPLETE ONLY when >= 75% of days have real finished workouts
            if (meetsCompletionXpThreshold(program)) {
                String finishTag = "[Programa:P" + program.getId() + ":COMPLETADO]";
                xpAwarded += progressService.awardUniqueMilestoneXp(
                        user.getId(),
                        finishTag,
                        XP_PROGRAM_COMPLETE,
                        finishTag + " Mesociclo completado: " + program.getName());
            }
        } else {
            program.setCurrentWeek(lowestIncompleteWeek.get());
        }

        programRepository.saveAndFlush(program);
        return toDTO(program, xpAwarded);
    }

    /**
     * Phase 1 of deadlock-safe workout-finish auto-completion: acquires the pessimistic write lock on
     * the user's active TrainingProgram BEFORE ChallengeParticipant or UserProgress locks are taken,
     * preserving the strict global lock order: Workout -> TrainingProgram -> ChallengeParticipant -> UserProgress.
     */
    @Transactional
    public AutoCompleteOutcome lockAndMarkNextMatchingDayForWorkout(User user, Workout workout) {
        if (user == null || workout == null || workout.getRoutine() == null || workout.getFinishedAt() == null) {
            return AutoCompleteOutcome.none();
        }
        Long routineId = workout.getRoutine().getId();
        if (routineId == null) {
            return AutoCompleteOutcome.none();
        }

        // Guard against linking the same finished workout to multiple program days across any program
        if (workout.getId() != null && programDayRepository.existsByCompletedWorkoutId(workout.getId())) {
            return AutoCompleteOutcome.none();
        }

        // Select scalar ID only so Hibernate's L1 cache does not hold a pre-lock TrainingProgram snapshot
        List<Long> activeIds = programRepository.findActiveProgramIdsByUserId(user.getId());
        if (activeIds.isEmpty()) {
            return AutoCompleteOutcome.none();
        }

        TrainingProgram program = programRepository.findByIdForUpdate(activeIds.get(0)).orElse(null);
        if (program == null || !Boolean.TRUE.equals(program.getActive())) {
            return AutoCompleteOutcome.none();
        }

        // Guard against double-linking if the athlete manually linked this workout before finishing it
        if (workout.getId() != null) {
            boolean alreadyLinked = program.getDays().stream()
                    .anyMatch(d -> d.getCompletedWorkout() != null && workout.getId().equals(d.getCompletedWorkout().getId()));
            if (alreadyLinked) {
                return AutoCompleteOutcome.none();
            }
        }

        Optional<ProgramDay> matchingDayOpt = program.getDays().stream()
                .filter(d -> d.getCompletedAt() == null
                        && d.getRoutine() != null
                        && routineId.equals(d.getRoutine().getId()))
                .min(Comparator.comparingInt(ProgramDay::getWeekNumber)
                        .thenComparingInt(ProgramDay::getDayNumber));

        if (matchingDayOpt.isEmpty()) {
            return AutoCompleteOutcome.none();
        }

        LocalDateTime now = LocalDateTime.now();
        ProgramDay day = matchingDayOpt.get();
        day.setCompletedWorkout(workout);
        day.setCompletedAt(now);
        programDayRepository.saveAndFlush(day);

        Optional<Integer> lowestIncompleteWeek = program.getDays().stream()
                .filter(d -> d.getCompletedAt() == null)
                .map(ProgramDay::getWeekNumber)
                .min(Integer::compareTo);

        boolean programCompleted = false;
        boolean completionXpEligible = false;
        if (lowestIncompleteWeek.isEmpty()) {
            program.setCurrentWeek(program.getDurationWeeks());
            if (program.getCompletedAt() == null) {
                program.setCompletedAt(now);
                programCompleted = true;
            }
            completionXpEligible = meetsCompletionXpThreshold(program);
        } else {
            program.setCurrentWeek(lowestIncompleteWeek.get());
        }
        programRepository.saveAndFlush(program);

        return new AutoCompleteOutcome(
                program.getId(),
                day.getId(),
                day.getTitle(),
                program.getName(),
                true,
                programCompleted,
                completionXpEligible,
                0,
                0
        );
    }

    /**
     * Phase 2 of deadlock-safe auto-completion: awards idempotent milestone XP (+30 day, +200 mesocycle)
     * once TrainingProgram and UserProgress locks are ordered cleanly in the active transaction.
     */
    @Transactional
    public AutoCompleteOutcome awardProgramMilestoneXp(User user, AutoCompleteOutcome marked) {
        if (user == null || marked == null || !marked.dayCompleted()) {
            return AutoCompleteOutcome.none();
        }
        String dayTag = "[Programa:P" + marked.programId() + ":D" + marked.dayId() + "]";
        int dayXp = progressService.awardUniqueMilestoneXp(
                user.getId(),
                dayTag,
                XP_PROGRAM_DAY,
                dayTag + " Sesión completada: " + marked.dayTitle());

        int completionXp = 0;
        if (marked.completionXpEligible()) {
            String finishTag = "[Programa:P" + marked.programId() + ":COMPLETADO]";
            completionXp = progressService.awardUniqueMilestoneXp(
                    user.getId(),
                    finishTag,
                    XP_PROGRAM_COMPLETE,
                    finishTag + " Mesociclo completado: " + marked.programName());
        }
        return new AutoCompleteOutcome(
                marked.programId(),
                marked.dayId(),
                marked.dayTitle(),
                marked.programName(),
                true,
                marked.programCompleted(),
                marked.completionXpEligible(),
                dayXp,
                completionXp
        );
    }

    /**
     * Self-contained convenience method that atomically locks the active TrainingProgram, marks the
     * earliest matching uncompleted ProgramDay completed, and awards idempotent milestone XP.
     */
    @Transactional
    public AutoCompleteOutcome autoCompleteNextMatchingDayForWorkout(User user, Workout workout) {
        AutoCompleteOutcome marked = lockAndMarkNextMatchingDayForWorkout(user, workout);
        if (!marked.dayCompleted()) {
            return marked;
        }
        return awardProgramMilestoneXp(user, marked);
    }

    @Transactional
    public void deleteProgram(User user, Long programId) {
        TrainingProgram program = programRepository.findByIdForUpdate(programId)
                .orElseThrow(() -> new ResourceNotFoundException("Programa de entrenamiento no encontrado."));
        if (!program.getUser().getId().equals(user.getId())) {
            throw new ForbiddenException("No tienes permiso para eliminar este programa.");
        }
        Set<Long> candidateRoutineIds = program.getDays().stream()
                .map(ProgramDay::getRoutine)
                .filter(Objects::nonNull)
                .filter(r -> r.getCreator().getId().equals(user.getId())
                        && !Boolean.TRUE.equals(r.getIsPublic())
                        && !Boolean.TRUE.equals(r.getIsClubTemplate()))
                .map(Routine::getId)
                .collect(Collectors.toCollection(LinkedHashSet::new));

        programRepository.delete(program);
        programRepository.flush();

        for (Long routineId : candidateRoutineIds) {
            if (workoutRepository.countByRoutineId(routineId) == 0
                    && programDayRepository.countByRoutineId(routineId) == 0
                    && routineRepository.countBySourceRoutineId(routineId) == 0) {
                routineRepository.deleteById(routineId);
            }
        }
    }

    private static boolean meetsCompletionXpThreshold(TrainingProgram program) {
        int totalDays = program.getDays().size();
        if (totalDays == 0) {
            return false;
        }
        long finishedWorkoutDays = program.getDays().stream()
                .filter(d -> d.getCompletedWorkout() != null && d.getCompletedWorkout().getFinishedAt() != null)
                .count();
        return finishedWorkoutDays * 4L >= totalDays * 3L;
    }

    // ------------------------------------------------------------------ Periodization Math

    public static double computeWeekRpe(int week, int accumulationWeeks, boolean isDeload) {
        if (isDeload) return 6.5;
        if (accumulationWeeks <= 1) return 8.0;
        double progress = (double) (week - 1) / (accumulationWeeks - 1);
        double raw = 7.0 + progress * 2.0; // 7.0 -> 9.0 across accumulation weeks
        return Math.round(raw * 2.0) / 2.0; // clean 0.5 RPE increments (7.0, 7.5, 8.0, 8.5, 9.0)
    }

    public static double computeWeekVolumeMultiplier(int week, int accumulationWeeks, boolean isDeload) {
        if (isDeload) return 0.65;
        if (accumulationWeeks <= 1) return 1.0;
        double progress = (double) (week - 1) / (accumulationWeeks - 1);
        double raw = 1.0 + progress * 0.2; // 1.00 -> 1.20 progressive volume accumulation
        return Math.round(raw * 100.0) / 100.0;
    }

    // ------------------------------------------------------------------ Split & Exercise Builders

    private static String splitNameFor(int daysPerWeek) {
        return switch (daysPerWeek) {
            case 3 -> "Full Body A/B/C";
            case 4 -> "Upper / Lower";
            case 5 -> "PPL + Upper / Lower";
            default -> "Push / Pull / Legs x2";
        };
    }

    private static String shortSlotTitle(String title) {
        int sep = title.indexOf('·');
        return sep > 0 ? title.substring(0, sep).trim() : title;
    }

    private static String normalizeExperience(String raw) {
        if (raw == null || raw.isBlank()) return "INTERMEDIATE";
        String up = raw.trim().toUpperCase(Locale.ROOT);
        if (up.equals("BEGINNER") || up.equals("ADVANCED")) return up;
        return "INTERMEDIATE";
    }

    private static String buildDefaultDescription(ProgramGoal goal, String splitLabel, int weeks,
                                                  int daysPerWeek, String expLevel, boolean includeDeload,
                                                  String coachNote) {
        String base = "Mesociclo periodizado de " + weeks + " semanas (" + daysPerWeek + " días/sem · " + splitLabel
                + ") orientado a " + goal.getLabelEs() + " · Nivel " + expLevel
                + (includeDeload ? " · Semana " + weeks + " de descarga activa." : ".");
        if (coachNote != null && !coachNote.isBlank()) {
            base = base + " Nota coach: " + coachNote.trim();
        }
        return OrganizationAccessGuard.clamp(base, 400);
    }

    private List<RoutineExercise> buildExercisesForSlot(Routine routine,
                                                        SplitSlot slot,
                                                        ProgramGoal goal,
                                                        String expLevel,
                                                        Map<String, Exercise> byNormalizedName,
                                                        Map<MuscleGroup, List<Exercise>> byMuscle,
                                                        List<Exercise> catalog) {
        List<RoutineExercise> list = new ArrayList<>();
        Set<Long> usedIds = new HashSet<>();
        int setDelta = switch (expLevel) {
            case "BEGINNER" -> -1;
            case "ADVANCED" -> 1;
            default -> 0;
        };

        int order = 0;
        for (ExercisePick pick : slot.picks()) {
            Exercise chosen = resolveExercise(pick, byNormalizedName, byMuscle, catalog, usedIds);
            if (chosen == null) continue;
            usedIds.add(chosen.getId());

            boolean isCompound = pick.primaryCompound() || chosen.getCategory() == ExerciseCategory.COMPOUND;
            int baseSets = baseSetsFor(goal, pick.primaryCompound(), isCompound);
            int targetSets = Math.max(2, Math.min(5, baseSets + setDelta));
            String targetReps = repRangeFor(goal, pick.primaryCompound(), isCompound);
            int restSec = restSecondsFor(goal, pick.primaryCompound(), isCompound);

            list.add(RoutineExercise.builder()
                    .routine(routine)
                    .exercise(chosen)
                    .orderIndex(order++)
                    .targetSets(targetSets)
                    .targetReps(targetReps)
                    .restSeconds(restSec)
                    .notes(pick.primaryCompound() ? "Ejercicio principal · Progresión de carga" : "Trabajo complementario controlado")
                    .build());
        }
        return list;
    }

    private static Exercise resolveExercise(ExercisePick pick,
                                            Map<String, Exercise> byNormalizedName,
                                            Map<MuscleGroup, List<Exercise>> byMuscle,
                                            List<Exercise> catalog,
                                            Set<Long> usedIds) {
        Exercise exact = byNormalizedName.get(normalizeName(pick.preferredName()));
        if (exact != null && !usedIds.contains(exact.getId())) {
            return exact;
        }
        List<Exercise> muscleList = byMuscle.getOrDefault(pick.fallbackMuscle(), List.of());
        for (Exercise e : muscleList) {
            if (!usedIds.contains(e.getId())) return e;
        }
        for (Exercise e : catalog) {
            if (!usedIds.contains(e.getId())) return e;
        }
        return null;
    }

    private static int baseSetsFor(ProgramGoal goal, boolean primary, boolean compound) {
        return switch (goal) {
            case STRENGTH -> primary ? 4 : 3;
            case HYPERTROPHY -> primary ? 4 : 3;
            case FAT_LOSS -> 3;
            case ATHLETIC -> primary ? 4 : 3;
            case POWERBUILDING -> primary ? 4 : (compound ? 3 : 3);
        };
    }

    private static String repRangeFor(ProgramGoal goal, boolean primary, boolean compound) {
        return switch (goal) {
            case STRENGTH -> primary ? "3-5" : (compound ? "5-8" : "8-10");
            case HYPERTROPHY -> primary ? "6-10" : (compound ? "8-12" : "10-15");
            case FAT_LOSS -> primary ? "8-12" : "12-15";
            case ATHLETIC -> primary ? "4-6" : (compound ? "6-10" : "10-12");
            case POWERBUILDING -> primary ? "4-6" : (compound ? "8-10" : "10-14");
        };
    }

    private static int restSecondsFor(ProgramGoal goal, boolean primary, boolean compound) {
        return switch (goal) {
            case STRENGTH -> primary ? 180 : (compound ? 150 : 90);
            case HYPERTROPHY -> primary ? 120 : (compound ? 90 : 60);
            case FAT_LOSS -> primary ? 75 : 45;
            case ATHLETIC -> primary ? 150 : 90;
            case POWERBUILDING -> primary ? 165 : (compound ? 105 : 60);
        };
    }

    private static List<SplitSlot> buildSplitSlots(int daysPerWeek) {
        return switch (daysPerWeek) {
            case 3 -> List.of(
                    new SplitSlot("Full Body A · Empuje & Pierna", "QUADRICEPS, CHEST, BACK, SHOULDERS, CORE", List.of(
                            new ExercisePick("Sentadilla", MuscleGroup.QUADRICEPS, true),
                            new ExercisePick("Press Banca", MuscleGroup.CHEST, true),
                            new ExercisePick("Remo con Barra", MuscleGroup.BACK, false),
                            new ExercisePick("Press Militar", MuscleGroup.SHOULDERS, false),
                            new ExercisePick("Elevaciones Laterales", MuscleGroup.SHOULDERS, false),
                            new ExercisePick("Plancha", MuscleGroup.ABS, false)
                    )),
                    new SplitSlot("Full Body B · Bisagra & Tracción", "HAMSTRINGS, BACK, CHEST, BICEPS", List.of(
                            new ExercisePick("Peso Muerto Rumano", MuscleGroup.HAMSTRINGS, true),
                            new ExercisePick("Dominadas", MuscleGroup.BACK, true),
                            new ExercisePick("Press Inclinado Mancuernas", MuscleGroup.CHEST, false),
                            new ExercisePick("Prensa de Piernas", MuscleGroup.QUADRICEPS, false),
                            new ExercisePick("Curl con Barra", MuscleGroup.BICEPS, false),
                            new ExercisePick("Face Pull", MuscleGroup.BACK, false)
                    )),
                    new SplitSlot("Full Body C · Fuerza Mixta & Glúteo", "GLUTES, CHEST, BACK, TRICEPS, ABS", List.of(
                            new ExercisePick("Hip Thrust", MuscleGroup.GLUTES, true),
                            new ExercisePick("Sentadilla Búlgara", MuscleGroup.QUADRICEPS, true),
                            new ExercisePick("Jalón al Pecho", MuscleGroup.BACK, false),
                            new ExercisePick("Fondos en Paralelas", MuscleGroup.CHEST, false),
                            new ExercisePick("Extensiones en Polea", MuscleGroup.TRICEPS, false),
                            new ExercisePick("Ab Wheel", MuscleGroup.ABS, false)
                    ))
            );
            case 4 -> List.of(
                    new SplitSlot("Upper A · Fuerza Torso", "CHEST, BACK, SHOULDERS, BICEPS, TRICEPS", List.of(
                            new ExercisePick("Press Banca", MuscleGroup.CHEST, true),
                            new ExercisePick("Remo con Barra", MuscleGroup.BACK, true),
                            new ExercisePick("Press Militar", MuscleGroup.SHOULDERS, false),
                            new ExercisePick("Jalón al Pecho", MuscleGroup.BACK, false),
                            new ExercisePick("Curl con Barra", MuscleGroup.BICEPS, false),
                            new ExercisePick("Extensiones en Polea", MuscleGroup.TRICEPS, false)
                    )),
                    new SplitSlot("Lower A · Cuádriceps & Core", "QUADRICEPS, HAMSTRINGS, CALVES, CORE", List.of(
                            new ExercisePick("Sentadilla", MuscleGroup.QUADRICEPS, true),
                            new ExercisePick("Peso Muerto Rumano", MuscleGroup.HAMSTRINGS, true),
                            new ExercisePick("Prensa de Piernas", MuscleGroup.QUADRICEPS, false),
                            new ExercisePick("Extensiones de Cuádriceps", MuscleGroup.QUADRICEPS, false),
                            new ExercisePick("Elevación de Gemelos de Pie", MuscleGroup.CALVES, false),
                            new ExercisePick("Plancha", MuscleGroup.ABS, false)
                    )),
                    new SplitSlot("Upper B · Hipertrofia Torso", "CHEST, BACK, SHOULDERS, TRICEPS, BICEPS", List.of(
                            new ExercisePick("Press Inclinado Mancuernas", MuscleGroup.CHEST, true),
                            new ExercisePick("Dominadas", MuscleGroup.BACK, true),
                            new ExercisePick("Press Hombro Mancuernas", MuscleGroup.SHOULDERS, false),
                            new ExercisePick("Remo con Mancuerna", MuscleGroup.BACK, false),
                            new ExercisePick("Elevaciones Laterales", MuscleGroup.SHOULDERS, false),
                            new ExercisePick("Press Francés", MuscleGroup.TRICEPS, false),
                            new ExercisePick("Curl Martillo", MuscleGroup.BICEPS, false)
                    )),
                    new SplitSlot("Lower B · Cadena Posterior & Glúteo", "HAMSTRINGS, GLUTES, QUADRICEPS, CALVES, ABS", List.of(
                            new ExercisePick("Peso Muerto Convencional", MuscleGroup.HAMSTRINGS, true),
                            new ExercisePick("Hip Thrust", MuscleGroup.GLUTES, true),
                            new ExercisePick("Sentadilla Búlgara", MuscleGroup.QUADRICEPS, false),
                            new ExercisePick("Curl Femoral Tumbado", MuscleGroup.HAMSTRINGS, false),
                            new ExercisePick("Elevación de Gemelos Sentado", MuscleGroup.CALVES, false),
                            new ExercisePick("Ab Wheel", MuscleGroup.ABS, false)
                    ))
            );
            case 5 -> List.of(
                    new SplitSlot("Push · Pecho, Hombro & Tríceps", "CHEST, SHOULDERS, TRICEPS", List.of(
                            new ExercisePick("Press Banca", MuscleGroup.CHEST, true),
                            new ExercisePick("Press Militar", MuscleGroup.SHOULDERS, true),
                            new ExercisePick("Press Inclinado Mancuernas", MuscleGroup.CHEST, false),
                            new ExercisePick("Elevaciones Laterales", MuscleGroup.SHOULDERS, false),
                            new ExercisePick("Fondos en Paralelas", MuscleGroup.CHEST, false),
                            new ExercisePick("Extensiones en Polea", MuscleGroup.TRICEPS, false)
                    )),
                    new SplitSlot("Pull · Espalda & Bíceps", "BACK, LATS, BICEPS, TRAPS", List.of(
                            new ExercisePick("Dominadas", MuscleGroup.BACK, true),
                            new ExercisePick("Remo con Barra", MuscleGroup.BACK, true),
                            new ExercisePick("Jalón al Pecho", MuscleGroup.BACK, false),
                            new ExercisePick("Face Pull", MuscleGroup.BACK, false),
                            new ExercisePick("Curl con Barra", MuscleGroup.BICEPS, false),
                            new ExercisePick("Curl Martillo", MuscleGroup.BICEPS, false)
                    )),
                    new SplitSlot("Legs · Pierna Completa", "QUADRICEPS, HAMSTRINGS, GLUTES, CALVES", List.of(
                            new ExercisePick("Sentadilla", MuscleGroup.QUADRICEPS, true),
                            new ExercisePick("Peso Muerto Rumano", MuscleGroup.HAMSTRINGS, true),
                            new ExercisePick("Prensa de Piernas", MuscleGroup.QUADRICEPS, false),
                            new ExercisePick("Curl Femoral Tumbado", MuscleGroup.HAMSTRINGS, false),
                            new ExercisePick("Elevación de Gemelos de Pie", MuscleGroup.CALVES, false),
                            new ExercisePick("Plancha", MuscleGroup.ABS, false)
                    )),
                    new SplitSlot("Upper · Torso Fuerza & Balance", "CHEST, BACK, SHOULDERS, TRICEPS, BICEPS", List.of(
                            new ExercisePick("Press Banca Mancuernas", MuscleGroup.CHEST, true),
                            new ExercisePick("Remo con Mancuerna", MuscleGroup.BACK, true),
                            new ExercisePick("Press Arnold", MuscleGroup.SHOULDERS, false),
                            new ExercisePick("Jalón Agarre Cerrado", MuscleGroup.LATS, false),
                            new ExercisePick("Press Francés", MuscleGroup.TRICEPS, false),
                            new ExercisePick("Curl Scott", MuscleGroup.BICEPS, false)
                    )),
                    new SplitSlot("Lower · Bisagra, Glúteo & Core", "HAMSTRINGS, GLUTES, QUADRICEPS, ABS", List.of(
                            new ExercisePick("Peso Muerto Convencional", MuscleGroup.HAMSTRINGS, true),
                            new ExercisePick("Hip Thrust", MuscleGroup.GLUTES, true),
                            new ExercisePick("Sentadilla Búlgara", MuscleGroup.QUADRICEPS, false),
                            new ExercisePick("Extensiones de Cuádriceps", MuscleGroup.QUADRICEPS, false),
                            new ExercisePick("Elevación de Gemelos Sentado", MuscleGroup.CALVES, false),
                            new ExercisePick("Ab Wheel", MuscleGroup.ABS, false)
                    ))
            );
            default -> List.of(
                    new SplitSlot("Push A · Fuerza Empuje", "CHEST, SHOULDERS, TRICEPS", List.of(
                            new ExercisePick("Press Banca", MuscleGroup.CHEST, true),
                            new ExercisePick("Press Militar", MuscleGroup.SHOULDERS, true),
                            new ExercisePick("Press Inclinado Mancuernas", MuscleGroup.CHEST, false),
                            new ExercisePick("Elevaciones Laterales", MuscleGroup.SHOULDERS, false),
                            new ExercisePick("Extensiones en Polea", MuscleGroup.TRICEPS, false)
                    )),
                    new SplitSlot("Pull A · Fuerza Tracción", "BACK, LATS, BICEPS", List.of(
                            new ExercisePick("Dominadas", MuscleGroup.BACK, true),
                            new ExercisePick("Remo con Barra", MuscleGroup.BACK, true),
                            new ExercisePick("Jalón al Pecho", MuscleGroup.BACK, false),
                            new ExercisePick("Face Pull", MuscleGroup.BACK, false),
                            new ExercisePick("Curl con Barra", MuscleGroup.BICEPS, false)
                    )),
                    new SplitSlot("Legs A · Cuádriceps Dominante", "QUADRICEPS, GLUTES, CALVES, CORE", List.of(
                            new ExercisePick("Sentadilla", MuscleGroup.QUADRICEPS, true),
                            new ExercisePick("Prensa de Piernas", MuscleGroup.QUADRICEPS, false),
                            new ExercisePick("Sentadilla Búlgara", MuscleGroup.QUADRICEPS, false),
                            new ExercisePick("Extensiones de Cuádriceps", MuscleGroup.QUADRICEPS, false),
                            new ExercisePick("Elevación de Gemelos de Pie", MuscleGroup.CALVES, false),
                            new ExercisePick("Plancha", MuscleGroup.ABS, false)
                    )),
                    new SplitSlot("Push B · Hipertrofia Empuje", "CHEST, SHOULDERS, TRICEPS", List.of(
                            new ExercisePick("Press Banca Mancuernas", MuscleGroup.CHEST, true),
                            new ExercisePick("Fondos en Paralelas", MuscleGroup.CHEST, true),
                            new ExercisePick("Press Arnold", MuscleGroup.SHOULDERS, false),
                            new ExercisePick("Cruces en Polea", MuscleGroup.CHEST, false),
                            new ExercisePick("Press Francés", MuscleGroup.TRICEPS, false)
                    )),
                    new SplitSlot("Pull B · Hipertrofia Tracción", "BACK, LATS, TRAPS, BICEPS", List.of(
                            new ExercisePick("Remo con Mancuerna", MuscleGroup.BACK, true),
                            new ExercisePick("Jalón Agarre Cerrado", MuscleGroup.LATS, true),
                            new ExercisePick("Remo en Máquina", MuscleGroup.BACK, false),
                            new ExercisePick("Pájaros", MuscleGroup.SHOULDERS, false),
                            new ExercisePick("Curl Martillo", MuscleGroup.BICEPS, false)
                    )),
                    new SplitSlot("Legs B · Posterior & Glúteo", "HAMSTRINGS, GLUTES, CALVES, ABS", List.of(
                            new ExercisePick("Peso Muerto Convencional", MuscleGroup.HAMSTRINGS, true),
                            new ExercisePick("Hip Thrust", MuscleGroup.GLUTES, true),
                            new ExercisePick("Peso Muerto Rumano", MuscleGroup.HAMSTRINGS, false),
                            new ExercisePick("Curl Femoral Sentado", MuscleGroup.HAMSTRINGS, false),
                            new ExercisePick("Elevación de Gemelos Sentado", MuscleGroup.CALVES, false),
                            new ExercisePick("Ab Wheel", MuscleGroup.ABS, false)
                    ))
            );
        };
    }

    private static String normalizeName(String name) {
        if (name == null) return "";
        return Normalizer.normalize(name, Normalizer.Form.NFD)
                .replaceAll("\\p{M}", "")
                .toLowerCase(Locale.ROOT)
                .trim();
    }

    // ------------------------------------------------------------------ DTO Mapping

    public static TrainingProgramDTO toDTO(TrainingProgram p, Integer xpAwarded) {
        List<ProgramDay> ordered = p.getDays().stream()
                .sorted(Comparator.comparingInt(ProgramDay::getWeekNumber).thenComparingInt(ProgramDay::getDayNumber))
                .toList();

        List<ProgramDayDTO> flatDays = ordered.stream().map(ProgramService::toDayDTO).toList();
        int totalDays = flatDays.size();
        int completedDays = (int) flatDays.stream().filter(ProgramDayDTO::isCompleted).count();
        double adherencePct = totalDays == 0 ? 0.0
                : OrganizationAccessGuard.round1((completedDays * 100.0) / totalDays);

        ProgramDayDTO nextDay = flatDays.stream()
                .filter(d -> !d.isCompleted())
                .findFirst()
                .orElse(null);

        Map<Integer, List<ProgramDayDTO>> grouped = flatDays.stream()
                .collect(Collectors.groupingBy(ProgramDayDTO::getWeekNumber, LinkedHashMap::new, Collectors.toList()));

        List<ProgramWeekDTO> weeks = new ArrayList<>();
        for (Map.Entry<Integer, List<ProgramDayDTO>> entry : grouped.entrySet()) {
            List<ProgramDayDTO> wDays = entry.getValue();
            int wComp = (int) wDays.stream().filter(ProgramDayDTO::isCompleted).count();
            ProgramDayDTO first = wDays.get(0);
            weeks.add(ProgramWeekDTO.builder()
                    .weekNumber(entry.getKey())
                    .isDeload(first.isDeload())
                    .intensityRpeTarget(first.getIntensityRpeTarget())
                    .volumeMultiplier(first.getVolumeMultiplier())
                    .completedDays(wComp)
                    .totalDays(wDays.size())
                    .completed(wComp == wDays.size() && !wDays.isEmpty())
                    .days(wDays)
                    .build());
        }

        return TrainingProgramDTO.builder()
                .id(p.getId())
                .userId(p.getUser().getId())
                .organizationId(p.getOrganization() != null ? p.getOrganization().getId() : null)
                .organizationName(p.getOrganization() != null ? p.getOrganization().getName() : null)
                .assignedByUserId(p.getAssignedBy() != null ? p.getAssignedBy().getId() : null)
                .assignedByName(p.getAssignedBy() != null ? OrganizationAccessGuard.displayName(p.getAssignedBy()) : null)
                .name(p.getName())
                .description(p.getDescription())
                .goal(p.getGoal())
                .durationWeeks(p.getDurationWeeks())
                .daysPerWeek(p.getDaysPerWeek())
                .currentWeek(p.getCurrentWeek())
                .deloadWeek(p.getDeloadWeek())
                .active(Boolean.TRUE.equals(p.getActive()))
                .startedAt(p.getStartedAt())
                .completedAt(p.getCompletedAt())
                .createdAt(p.getCreatedAt())
                .completedDays(completedDays)
                .totalDays(totalDays)
                .adherencePct(adherencePct)
                .nextDay(nextDay)
                .weeks(weeks)
                .days(flatDays)
                .xpAwarded(xpAwarded)
                .build();
    }

    private static ProgramDayDTO toDayDTO(ProgramDay d) {
        return ProgramDayDTO.builder()
                .id(d.getId())
                .weekNumber(d.getWeekNumber())
                .dayNumber(d.getDayNumber())
                .title(d.getTitle())
                .focusMuscles(d.getFocusMuscles())
                .isDeload(Boolean.TRUE.equals(d.getIsDeload()))
                .intensityRpeTarget(d.getIntensityRpeTarget())
                .volumeMultiplier(d.getVolumeMultiplier())
                .routineId(d.getRoutine() != null ? d.getRoutine().getId() : null)
                .routineName(d.getRoutine() != null ? d.getRoutine().getName() : null)
                .completedWorkoutId(d.getCompletedWorkout() != null ? d.getCompletedWorkout().getId() : null)
                .completedAt(d.getCompletedAt())
                .completed(d.getCompletedAt() != null)
                .build();
    }
}
