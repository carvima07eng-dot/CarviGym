package com.carvigym.api.ranking.repository;

import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.ranking.entity.UserMuscleRank;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface UserMuscleRankRepository extends JpaRepository<UserMuscleRank, Long> {

    List<UserMuscleRank> findByUserId(Long userId);

    Optional<UserMuscleRank> findByUserIdAndMuscleGroup(Long userId, MuscleGroup muscleGroup);

    Page<UserMuscleRank> findByMuscleGroupOrderByRankPointsDesc(MuscleGroup muscleGroup, Pageable pageable);

    List<UserMuscleRank> findByUserIdInAndMuscleGroupOrderByRankPointsDesc(List<Long> userIds, MuscleGroup muscleGroup);
}
