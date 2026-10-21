package com.carvigym.api.workout.repository;

import com.carvigym.api.workout.entity.Workout;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Optional;

public interface WorkoutRepository extends JpaRepository<Workout, Long> {

    Page<Workout> findByUserIdOrderByStartedAtDesc(Long userId, Pageable pageable);

    @Query("SELECT w FROM Workout w WHERE w.user.id = :userId AND w.startedAt >= :start AND w.startedAt < :end")
    List<Workout> findByUserIdAndDateRange(@Param("userId") Long userId,
                                            @Param("start") LocalDateTime start,
                                            @Param("end") LocalDateTime end);

    @Query("SELECT w FROM Workout w WHERE w.user.id = :userId AND w.finishedAt IS NULL ORDER BY w.startedAt DESC")
    Optional<Workout> findActiveWorkout(@Param("userId") Long userId);

    @Query("SELECT COUNT(w) FROM Workout w WHERE w.user.id = :userId AND w.finishedAt IS NOT NULL")
    long countCompletedByUserId(@Param("userId") Long userId);

    @Query("SELECT w FROM Workout w WHERE w.user.id = :userId " +
            "AND w.finishedAt >= :start AND w.finishedAt < :end ORDER BY w.startedAt")
    List<Workout> findFinishedBetween(@Param("userId") Long userId,
                                      @Param("start") LocalDateTime start,
                                      @Param("end") LocalDateTime end);

    @Query("SELECT w.user.id, SUM(w.totalVolume) FROM Workout w " +
            "WHERE w.finishedAt >= :start AND w.finishedAt < :end GROUP BY w.user.id")
    List<Object[]> sumVolumeByUserBetween(@Param("start") LocalDateTime start,
                                          @Param("end") LocalDateTime end);

    @Query("SELECT COUNT(w) FROM Workout w WHERE w.user.id = :userId " +
            "AND w.finishedAt >= :start AND w.finishedAt < :end")
    long countFinishedBetween(@Param("userId") Long userId,
                              @Param("start") LocalDateTime start,
                              @Param("end") LocalDateTime end);

    @Query("SELECT w FROM Workout w WHERE w.user.id = :userId AND w.finishedAt IS NOT NULL ORDER BY w.startedAt DESC")
    Page<Workout> findCompletedByUserId(@Param("userId") Long userId, Pageable pageable);
}
