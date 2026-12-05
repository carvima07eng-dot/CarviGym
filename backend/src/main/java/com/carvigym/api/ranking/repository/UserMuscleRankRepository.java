package com.carvigym.api.ranking.repository;

import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.ranking.entity.UserMuscleRank;
import jakarta.persistence.LockModeType;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface UserMuscleRankRepository extends JpaRepository<UserMuscleRank, Long> {

    List<UserMuscleRank> findByUserId(Long userId);

    Optional<UserMuscleRank> findByUserIdAndMuscleGroup(Long userId, MuscleGroup muscleGroup);

    /** Locks ONLY the user_muscle_ranks row (no join to users) to enforce deterministic lock order. */
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT r FROM UserMuscleRank r WHERE r.user.id = :userId AND r.muscleGroup = :muscleGroup")
    Optional<UserMuscleRank> findByUserIdAndMuscleGroupForUpdate(@Param("userId") Long userId,
                                                                 @Param("muscleGroup") MuscleGroup muscleGroup);

    /**
     * Locks non-demo rank rows in strict (user_id ASC, muscle_group ASC) order matching recalculateRanks,
     * using a subquery on users so PostgreSQL FOR UPDATE never locks the users table.
     */
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT r FROM UserMuscleRank r WHERE r.user.id IN (SELECT u.id FROM User u WHERE u.isDemo = false) " +
            "ORDER BY r.user.id ASC, r.muscleGroup ASC")
    List<UserMuscleRank> findAllNonDemoOrderedForUpdate();

    @EntityGraph(attributePaths = "user")
    @Query("SELECT r FROM UserMuscleRank r WHERE r.user.isDemo = false ORDER BY r.user.id ASC, r.muscleGroup ASC")
    List<UserMuscleRank> findAllNonDemoOrdered();

    @EntityGraph(attributePaths = "user")
    @Query("SELECT r FROM UserMuscleRank r WHERE r.muscleGroup = :muscleGroup AND r.user.isDemo = false ORDER BY r.rankPoints DESC")
    Page<UserMuscleRank> findByMuscleGroupOrderByRankPointsDesc(@Param("muscleGroup") MuscleGroup muscleGroup, Pageable pageable);

    @EntityGraph(attributePaths = "user")
    List<UserMuscleRank> findByUserIdInAndMuscleGroupOrderByRankPointsDesc(List<Long> userIds, MuscleGroup muscleGroup);
}
