package com.carvigym.api.workout.repository;

import com.carvigym.api.workout.entity.Workout;
import jakarta.persistence.LockModeType;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDateTime;
import java.util.Collection;
import java.util.List;
import java.util.Optional;

public interface WorkoutRepository extends JpaRepository<Workout, Long> {

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT w FROM Workout w WHERE w.id = :id")
    Optional<Workout> findByIdForUpdate(@Param("id") Long id);

    Page<Workout> findByUserIdOrderByStartedAtDesc(Long userId, Pageable pageable);

    @Query("SELECT w FROM Workout w WHERE w.user.id = :userId AND w.startedAt >= :start AND w.startedAt < :end ORDER BY w.startedAt DESC")
    List<Workout> findByUserIdAndDateRange(@Param("userId") Long userId,
                                            @Param("start") LocalDateTime start,
                                            @Param("end") LocalDateTime end);

    @Query("SELECT w FROM Workout w WHERE w.user.id = :userId AND w.finishedAt IS NULL ORDER BY w.startedAt DESC")
    List<Workout> findActiveWorkouts(@Param("userId") Long userId);

    default Optional<Workout> findActiveWorkout(Long userId) {
        List<Workout> active = findActiveWorkouts(userId);
        return active.isEmpty() ? Optional.empty() : Optional.of(active.get(0));
    }

    @Query("SELECT COUNT(w) FROM Workout w WHERE w.user.id = :userId AND w.finishedAt IS NOT NULL")
    long countCompletedByUserId(@Param("userId") Long userId);

    @EntityGraph(attributePaths = {"sets", "sets.exercise"})
    @Query("SELECT w FROM Workout w WHERE w.user.id = :userId " +
            "AND w.finishedAt >= :start AND w.finishedAt < :end ORDER BY w.startedAt")
    List<Workout> findFinishedBetween(@Param("userId") Long userId,
                                      @Param("start") LocalDateTime start,
                                      @Param("end") LocalDateTime end);

    /** Lightweight query without EntityGraph for heatmap/summary callers that do not read sets. */
    @Query("SELECT w FROM Workout w WHERE w.user.id = :userId " +
            "AND w.finishedAt >= :start AND w.finishedAt < :end ORDER BY w.startedAt")
    List<Workout> findFinishedSummariesBetween(@Param("userId") Long userId,
                                               @Param("start") LocalDateTime start,
                                               @Param("end") LocalDateTime end);

    @Query("SELECT COUNT(w), COALESCE(SUM(w.totalVolume), 0.0) FROM Workout w WHERE w.user.id = :userId " +
            "AND w.finishedAt >= :start AND w.finishedAt < :end")
    List<Object[]> summarizeFinishedBetween(@Param("userId") Long userId,
                                            @Param("start") LocalDateTime start,
                                            @Param("end") LocalDateTime end);

    @Query("SELECT w.user.id, SUM(w.totalVolume) FROM Workout w " +
            "WHERE w.user.isDemo = false AND w.finishedAt >= :start AND w.finishedAt < :end GROUP BY w.user.id")
    List<Object[]> sumVolumeByUserBetween(@Param("start") LocalDateTime start,
                                          @Param("end") LocalDateTime end);

    @Query("SELECT COUNT(sub.uid), COALESCE(SUM(CASE WHEN sub.vol < :volume THEN 1L ELSE 0L END), 0L) " +
            "FROM (SELECT w.user.id AS uid, COALESCE(SUM(w.totalVolume), 0.0) AS vol " +
            "FROM Workout w WHERE w.user.isDemo = false AND w.user.id <> :userId " +
            "AND w.finishedAt >= :start AND w.finishedAt < :end GROUP BY w.user.id) sub")
    List<Object[]> countVolumePercentilePeers(@Param("userId") Long userId,
                                              @Param("volume") double volume,
                                              @Param("start") LocalDateTime start,
                                              @Param("end") LocalDateTime end);

    @Query("SELECT COUNT(w) FROM Workout w WHERE w.user.id = :userId " +
            "AND w.finishedAt >= :start AND w.finishedAt < :end")
    long countFinishedBetween(@Param("userId") Long userId,
                              @Param("start") LocalDateTime start,
                              @Param("end") LocalDateTime end);

    @Query("SELECT COUNT(w) FROM Workout w WHERE w.user.id = :userId " +
            "AND w.routine.id = :routineId AND w.finishedAt >= :start AND w.finishedAt < :end")
    long countFinishedByRoutineBetween(@Param("userId") Long userId,
                                       @Param("routineId") Long routineId,
                                       @Param("start") LocalDateTime start,
                                       @Param("end") LocalDateTime end);

    @Query("SELECT w.routine.id, COUNT(w) FROM Workout w WHERE w.user.id = :userId " +
            "AND w.routine.id IN :routineIds AND w.finishedAt >= :start AND w.finishedAt < :end " +
            "GROUP BY w.routine.id")
    List<Object[]> countFinishedByRoutinesBetween(@Param("userId") Long userId,
                                                  @Param("routineIds") Collection<Long> routineIds,
                                                  @Param("start") LocalDateTime start,
                                                  @Param("end") LocalDateTime end);

    @Query("SELECT COUNT(w) FROM Workout w WHERE w.routine.id = :routineId")
    long countByRoutineId(@Param("routineId") Long routineId);

    @Query("SELECT w.user.id, COUNT(w), COALESCE(SUM(w.totalVolume), 0) FROM Workout w " +
            "WHERE w.user.id IN :userIds AND w.finishedAt >= :start AND w.finishedAt < :end GROUP BY w.user.id")
    List<Object[]> summarizeFinishedByUsersBetween(@Param("userIds") Collection<Long> userIds,
                                                   @Param("start") LocalDateTime start,
                                                   @Param("end") LocalDateTime end);

    @EntityGraph(attributePaths = "routine")
    @Query("SELECT w FROM Workout w WHERE w.user.id = :userId AND w.finishedAt IS NOT NULL ORDER BY w.startedAt DESC, w.id DESC")
    Page<Workout> findCompletedByUserId(@Param("userId") Long userId, Pageable pageable);

    @Query("SELECT w.user.id, COUNT(w), COALESCE(SUM(w.totalVolume), 0), MAX(w.finishedAt) " +
            "FROM Workout w WHERE w.user.id IN :userIds AND w.finishedAt >= :since GROUP BY w.user.id")
    List<Object[]> summarizeFinishedByUsersSince(@Param("userIds") Collection<Long> userIds,
                                                 @Param("since") LocalDateTime since);

    @Query("SELECT w.user.id, MAX(w.finishedAt) FROM Workout w " +
            "WHERE w.user.id IN :userIds AND w.finishedAt IS NOT NULL GROUP BY w.user.id")
    List<Object[]> findLastFinishedByUsers(@Param("userIds") Collection<Long> userIds);
}
