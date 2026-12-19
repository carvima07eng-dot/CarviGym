package com.carvigym.api.workout.repository;

import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.workout.entity.WorkoutSet;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDateTime;
import java.util.Collection;
import java.util.List;

public interface WorkoutSetRepository extends JpaRepository<WorkoutSet, Long> {

    List<WorkoutSet> findByWorkoutIdOrderBySetNumber(Long workoutId);

    @Query("SELECT ws.workout.id, " +
            "SUM(CASE WHEN ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP THEN 1 ELSE 0 END), " +
            "SUM(CASE WHEN ws.setType = com.carvigym.api.workout.entity.SetType.WARMUP THEN 1 ELSE 0 END), " +
            "COUNT(DISTINCT CASE WHEN ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP THEN ws.exercise.id END) " +
            "FROM WorkoutSet ws WHERE ws.workout.id IN :workoutIds GROUP BY ws.workout.id")
    List<Object[]> summarizeByWorkoutIds(@Param("workoutIds") Collection<Long> workoutIds);

    @Query("SELECT MAX(CASE WHEN ws.estimated1RM IS NOT NULL AND ws.estimated1RM > 0 THEN ws.estimated1RM WHEN ws.weight = 0 AND ws.reps > 0 THEN (ws.reps * 1.0) ELSE ws.estimated1RM END) FROM WorkoutSet ws " +
            "WHERE ws.workout.user.id = :userId AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "AND ws.exercise.muscleGroup = :muscleGroup")
    Double findBest1RMByUserAndMuscleGroup(@Param("userId") Long userId,
                                           @Param("muscleGroup") MuscleGroup muscleGroup);

    @Query("SELECT COALESCE(SUM(CASE WHEN ws.weight > 0 THEN ws.weight * ws.reps ELSE ws.reps END), 0) FROM WorkoutSet ws " +
            "WHERE ws.workout.user.id = :userId AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "AND ws.exercise.muscleGroup = :muscleGroup " +
            "AND ws.completedAt >= :start AND ws.completedAt < :end")
    Double findMonthlyVolumeByUserAndMuscleGroup(@Param("userId") Long userId,
                                                 @Param("muscleGroup") MuscleGroup muscleGroup,
                                                 @Param("start") LocalDateTime start,
                                                 @Param("end") LocalDateTime end);

    @Query("SELECT ws.exercise.muscleGroup, COALESCE(SUM(CASE WHEN ws.weight > 0 THEN ws.weight * ws.reps ELSE ws.reps END), 0) FROM WorkoutSet ws " +
            "WHERE ws.workout.user.id = :userId AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "AND ws.completedAt >= :start AND ws.completedAt < :end " +
            "GROUP BY ws.exercise.muscleGroup")
    List<Object[]> findVolumeByMuscleGroupBetween(@Param("userId") Long userId,
                                                  @Param("start") LocalDateTime start,
                                                  @Param("end") LocalDateTime end);

    @Query("SELECT ws.completedAt, (CASE WHEN ws.weight > 0 THEN ws.weight * ws.reps ELSE ws.reps END) FROM WorkoutSet ws " +
            "WHERE ws.workout.user.id = :userId AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "AND ws.completedAt >= :start AND ws.completedAt < :end")
    List<Object[]> findCompletedSetVolumesBetween(@Param("userId") Long userId,
                                                  @Param("start") LocalDateTime start,
                                                  @Param("end") LocalDateTime end);

    @Query("SELECT COUNT(DISTINCT CAST(ws.completedAt AS date)) FROM WorkoutSet ws " +
            "WHERE ws.workout.user.id = :userId AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "AND ws.exercise.muscleGroup = :muscleGroup " +
            "AND ws.completedAt >= :start AND ws.completedAt < :end")
    int countDistinctDaysByUserAndMuscleGroup(@Param("userId") Long userId,
                                              @Param("muscleGroup") MuscleGroup muscleGroup,
                                              @Param("start") LocalDateTime start,
                                              @Param("end") LocalDateTime end);

    @Query("SELECT MAX(CASE WHEN ws.estimated1RM IS NOT NULL AND ws.estimated1RM > 0 THEN ws.estimated1RM WHEN ws.weight = 0 AND ws.reps > 0 THEN (ws.reps * 1.0) ELSE ws.estimated1RM END) FROM WorkoutSet ws " +
            "WHERE ws.workout.user.isDemo = false AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "AND ws.exercise.muscleGroup = :muscleGroup")
    Double findGlobalBest1RMByMuscleGroup(@Param("muscleGroup") MuscleGroup muscleGroup);

    @Query("SELECT MAX(sub.vol) FROM (SELECT SUM(CASE WHEN ws.weight > 0 THEN ws.weight * ws.reps ELSE ws.reps END) as vol FROM WorkoutSet ws " +
            "WHERE ws.workout.user.isDemo = false AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "AND ws.exercise.muscleGroup = :muscleGroup " +
            "AND ws.completedAt >= :start AND ws.completedAt < :end " +
            "GROUP BY ws.workout.user.id) sub")
    Double findGlobalMaxMonthlyVolumeByMuscleGroup(@Param("muscleGroup") MuscleGroup muscleGroup,
                                                   @Param("start") LocalDateTime start,
                                                   @Param("end") LocalDateTime end);

    @Query("SELECT ws.workout.user.id, ws.exercise.muscleGroup, MAX(CASE WHEN ws.estimated1RM IS NOT NULL AND ws.estimated1RM > 0 THEN ws.estimated1RM WHEN ws.weight = 0 AND ws.reps > 0 THEN (ws.reps * 1.0) ELSE ws.estimated1RM END) FROM WorkoutSet ws " +
            "WHERE ws.workout.user.isDemo = false AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "GROUP BY ws.workout.user.id, ws.exercise.muscleGroup")
    List<Object[]> findAllBest1RMByUserAndMuscleGroup();

    @Query("SELECT ws.workout.user.id, ws.exercise.muscleGroup, COALESCE(SUM(CASE WHEN ws.weight > 0 THEN ws.weight * ws.reps ELSE ws.reps END), 0), " +
            "COUNT(DISTINCT CAST(ws.completedAt AS date)) FROM WorkoutSet ws " +
            "WHERE ws.workout.user.isDemo = false AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "AND ws.completedAt >= :start AND ws.completedAt < :end " +
            "GROUP BY ws.workout.user.id, ws.exercise.muscleGroup")
    List<Object[]> findAllMonthlyVolumeAndDaysByUserAndMuscleGroup(@Param("start") LocalDateTime start,
                                                                   @Param("end") LocalDateTime end);

    @Query("SELECT MAX(CASE WHEN ws.estimated1RM IS NOT NULL AND ws.estimated1RM > 0 THEN ws.estimated1RM WHEN ws.weight = 0 AND ws.reps > 0 THEN (ws.reps * 1.0) ELSE ws.estimated1RM END) FROM WorkoutSet ws " +
            "WHERE ws.workout.user.id = :userId AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "AND ws.exercise.id = :exerciseId")
    Double findBest1RMByUserAndExercise(@Param("userId") Long userId, @Param("exerciseId") Long exerciseId);

    @Query("SELECT MAX(CASE WHEN ws.estimated1RM IS NOT NULL AND ws.estimated1RM > 0 THEN ws.estimated1RM WHEN ws.weight = 0 AND ws.reps > 0 THEN (ws.reps * 1.0) ELSE ws.estimated1RM END) FROM WorkoutSet ws WHERE ws.workout.user.id = :userId " +
            "AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "AND ws.exercise.id = :exerciseId AND ws.workout.id <> :workoutId")
    Double findBest1RMByUserAndExerciseExcludingWorkout(@Param("userId") Long userId,
                                                        @Param("exerciseId") Long exerciseId,
                                                        @Param("workoutId") Long workoutId);

    @Query("SELECT ws.exercise.id, MAX(CASE WHEN ws.estimated1RM IS NOT NULL AND ws.estimated1RM > 0 THEN ws.estimated1RM WHEN ws.weight = 0 AND ws.reps > 0 THEN (ws.reps * 1.0) ELSE ws.estimated1RM END) FROM WorkoutSet ws " +
            "WHERE ws.workout.user.id = :userId AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "AND ws.exercise.id IN :exerciseIds AND ws.workout.id <> :workoutId " +
            "GROUP BY ws.exercise.id")
    List<Object[]> findBest1RMByUserAndExercisesExcludingWorkout(@Param("userId") Long userId,
                                                                 @Param("exerciseIds") Collection<Long> exerciseIds,
                                                                 @Param("workoutId") Long workoutId);

    @Query("SELECT MAX(CASE WHEN ws.estimated1RM IS NOT NULL AND ws.estimated1RM > 0 THEN ws.estimated1RM WHEN ws.weight = 0 AND ws.reps > 0 THEN (ws.reps * 1.0) ELSE ws.estimated1RM END) FROM WorkoutSet ws WHERE ws.workout.user.id = :userId " +
            "AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "AND ws.exercise.id = :exerciseId AND ws.completedAt < :before")
    Double findBest1RMByUserAndExerciseBefore(@Param("userId") Long userId,
                                              @Param("exerciseId") Long exerciseId,
                                              @Param("before") LocalDateTime before);

    @Query("SELECT ws.exercise.id, MAX(CASE WHEN ws.estimated1RM IS NOT NULL AND ws.estimated1RM > 0 THEN ws.estimated1RM WHEN ws.weight = 0 AND ws.reps > 0 THEN (ws.reps * 1.0) ELSE ws.estimated1RM END) FROM WorkoutSet ws " +
            "WHERE ws.workout.user.id = :userId AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "AND ws.exercise.id IN :exerciseIds AND ws.completedAt < :before " +
            "GROUP BY ws.exercise.id")
    List<Object[]> findBest1RMByUserAndExercisesBefore(@Param("userId") Long userId,
                                                       @Param("exerciseIds") Collection<Long> exerciseIds,
                                                       @Param("before") LocalDateTime before);

    @Query("SELECT ws FROM WorkoutSet ws JOIN FETCH ws.exercise " +
            "WHERE ws.workout.user.id = :userId AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "AND ws.completedAt >= :since")
    List<WorkoutSet> findByUserSince(@Param("userId") Long userId, @Param("since") LocalDateTime since);

    @Query("SELECT ws.exercise.muscleGroup, MAX(ws.completedAt) FROM WorkoutSet ws " +
            "WHERE ws.workout.user.id = :userId AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "GROUP BY ws.exercise.muscleGroup")
    List<Object[]> findLastTrainedByMuscle(@Param("userId") Long userId);

    @Query("SELECT ws.exercise.id, COUNT(ws) FROM WorkoutSet ws " +
            "WHERE ws.workout.user.id = :userId AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "GROUP BY ws.exercise.id")
    List<Object[]> countSetsByExercise(@Param("userId") Long userId);

    @Query("SELECT MAX(ws.weight) FROM WorkoutSet ws " +
            "WHERE ws.workout.user.id = :userId AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP")
    Double findMaxWeightByUser(@Param("userId") Long userId);

    @Query("SELECT ws FROM WorkoutSet ws JOIN FETCH ws.exercise " +
            "WHERE ws.workout.user.id = :userId AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "ORDER BY CASE " +
            "WHEN ws.estimated1RM IS NOT NULL AND ws.estimated1RM > 0 THEN ws.estimated1RM " +
            "WHEN ws.weight = 0 AND ws.reps > 0 THEN (ws.reps * 1.0) " +
            "ELSE ws.estimated1RM END DESC NULLS LAST, ws.verified DESC, ws.weight DESC, ws.reps DESC")
    List<WorkoutSet> findFinishedSetsOrderedByBest1RM(@Param("userId") Long userId);

    @Query("SELECT ws FROM WorkoutSet ws WHERE ws.workout.user.id = :userId " +
            "AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "AND ws.exercise.id = :exerciseId " +
            "ORDER BY ws.completedAt ASC")
    List<WorkoutSet> findByUserAndExerciseOrderByDate(@Param("userId") Long userId,
                                                      @Param("exerciseId") Long exerciseId);

    @Query("SELECT ws.workout.user.id, AVG(ws.formScore), COUNT(ws) FROM WorkoutSet ws " +
            "WHERE ws.workout.user.id IN :userIds AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "AND ws.formScore IS NOT NULL AND ws.completedAt >= :since GROUP BY ws.workout.user.id")
    List<Object[]> summarizeFormScoresByUsersSince(@Param("userIds") Collection<Long> userIds,
                                                   @Param("since") LocalDateTime since);

    @Query("SELECT COUNT(ws) FROM WorkoutSet ws WHERE ws.workout.user.id = :userId " +
            "AND ws.workout.finishedAt IS NOT NULL " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "AND ws.verified = true")
    long countVerifiedSetsByUser(@Param("userId") Long userId);

    @Query("SELECT ws.workout.id, COUNT(ws) FROM WorkoutSet ws " +
            "WHERE ws.workout.user.id = :userId AND ws.workout.finishedAt >= :start AND ws.workout.finishedAt < :end " +
            "AND ws.setType <> com.carvigym.api.workout.entity.SetType.WARMUP " +
            "GROUP BY ws.workout.id")
    List<Object[]> countSetsByWorkoutBetween(@Param("userId") Long userId,
                                             @Param("start") LocalDateTime start,
                                             @Param("end") LocalDateTime end);
}
