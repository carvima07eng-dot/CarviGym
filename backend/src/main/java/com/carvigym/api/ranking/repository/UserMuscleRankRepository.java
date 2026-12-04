package com.carvigym.api.ranking.repository;

import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.ranking.entity.UserMuscleRank;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface UserMuscleRankRepository extends JpaRepository<UserMuscleRank, Long> {

    List<UserMuscleRank> findByUserId(Long userId);

    Optional<UserMuscleRank> findByUserIdAndMuscleGroup(Long userId, MuscleGroup muscleGroup);

    @EntityGraph(attributePaths = "user")
    @Query("SELECT r FROM UserMuscleRank r WHERE r.muscleGroup = :muscleGroup AND r.user.isDemo = false ORDER BY r.rankPoints DESC")
    Page<UserMuscleRank> findByMuscleGroupOrderByRankPointsDesc(@Param("muscleGroup") MuscleGroup muscleGroup, Pageable pageable);

    @EntityGraph(attributePaths = "user")
    List<UserMuscleRank> findByUserIdInAndMuscleGroupOrderByRankPointsDesc(List<Long> userIds, MuscleGroup muscleGroup);
}
