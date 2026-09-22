package com.carvigym.api.exercise.repository;

import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.entity.MuscleGroup;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface ExerciseRepository extends JpaRepository<Exercise, Long> {

    List<Exercise> findByMuscleGroup(MuscleGroup muscleGroup);

    Optional<Exercise> findByNameIgnoreCase(String name);

    boolean existsByNameIgnoreCase(String name);

    @Query("SELECT e FROM Exercise e WHERE " +
            "(LOWER(e.name) LIKE LOWER(CONCAT('%', :search, '%')) OR :search IS NULL) AND " +
            "(e.muscleGroup = :muscleGroup OR :muscleGroup IS NULL) AND " +
            "(e.isDefault = true OR e.createdBy.id = :userId)")
    Page<Exercise> findExercises(@Param("search") String search,
                                  @Param("muscleGroup") MuscleGroup muscleGroup,
                                  @Param("userId") Long userId,
                                  Pageable pageable);

    List<Exercise> findByIsDefaultTrue();
}
