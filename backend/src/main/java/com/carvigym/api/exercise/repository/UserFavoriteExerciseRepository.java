package com.carvigym.api.exercise.repository;

import com.carvigym.api.exercise.entity.UserFavoriteExercise;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;

public interface UserFavoriteExerciseRepository extends JpaRepository<UserFavoriteExercise, Long> {

    @Query("SELECT f.exercise.id FROM UserFavoriteExercise f WHERE f.user.id = :userId")
    List<Long> findFavoriteExerciseIdsByUserId(@Param("userId") Long userId);

    boolean existsByUserIdAndExerciseId(Long userId, Long exerciseId);

    @Modifying
    @Query("DELETE FROM UserFavoriteExercise f WHERE f.user.id = :userId AND f.exercise.id = :exerciseId")
    void deleteByUserIdAndExerciseId(@Param("userId") Long userId, @Param("exerciseId") Long exerciseId);

    @Modifying
    @Query("DELETE FROM UserFavoriteExercise f WHERE f.exercise.id = :exerciseId")
    void deleteByExerciseId(@Param("exerciseId") Long exerciseId);
}
