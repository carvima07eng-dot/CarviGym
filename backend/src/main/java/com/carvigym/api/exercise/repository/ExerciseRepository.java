package com.carvigym.api.exercise.repository;

import com.carvigym.api.exercise.entity.Difficulty;
import com.carvigym.api.exercise.entity.Equipment;
import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.entity.MuscleGroup;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.Collection;
import java.util.List;
import java.util.Optional;

public interface ExerciseRepository extends JpaRepository<Exercise, Long> {

    List<Exercise> findByMuscleGroup(MuscleGroup muscleGroup);

    List<Exercise> findByMuscleGroupIn(Collection<MuscleGroup> muscleGroups);

    Optional<Exercise> findFirstByNameIgnoreCaseOrderByIsDefaultDescIdAsc(String name);

    default Optional<Exercise> findByNameIgnoreCase(String name) {
        return findFirstByNameIgnoreCaseOrderByIsDefaultDescIdAsc(name);
    }

    @Query("SELECT CASE WHEN COUNT(e) > 0 THEN true ELSE false END FROM Exercise e " +
            "WHERE LOWER(e.name) = LOWER(:name) " +
            "AND (e.isDefault = true OR (e.createdBy.id = :userId AND e.archived = false)) " +
            "AND (:excludeId IS NULL OR e.id <> :excludeId)")
    boolean existsConflictingNameForUser(@Param("name") String name,
                                         @Param("userId") Long userId,
                                         @Param("excludeId") Long excludeId);

    @Query("SELECT e FROM Exercise e WHERE e.archived = false AND " +
            "(:searchPattern IS NULL OR LOWER(e.name) LIKE :searchPattern ESCAPE '!') AND " +
            "(:muscleGroup IS NULL OR e.muscleGroup = :muscleGroup) AND " +
            "(:equipment IS NULL OR e.equipment = :equipment) AND " +
            "(:difficulty IS NULL OR e.difficulty = :difficulty) AND " +
            "(:favoritesOnly = false OR (:userId IS NOT NULL AND EXISTS (" +
            "  SELECT 1 FROM UserFavoriteExercise f WHERE f.user.id = :userId AND f.exercise.id = e.id))) AND " +
            "((:onlyCustom = true AND e.isDefault = false AND :userId IS NOT NULL AND e.createdBy.id = :userId) " +
            " OR (:onlyCustom = false AND (e.isDefault = true OR (:userId IS NOT NULL AND e.createdBy.id = :userId)))) " +
            "ORDER BY e.name ASC")
    Page<Exercise> findExercisesFiltered(@Param("searchPattern") String searchPattern,
                                         @Param("muscleGroup") MuscleGroup muscleGroup,
                                         @Param("equipment") Equipment equipment,
                                         @Param("difficulty") Difficulty difficulty,
                                         @Param("favoritesOnly") boolean favoritesOnly,
                                         @Param("onlyCustom") boolean onlyCustom,
                                         @Param("userId") Long userId,
                                         Pageable pageable);

    @Query("SELECT e FROM Exercise e WHERE e.archived = false AND (e.isDefault = true OR e.createdBy.id = :userId) ORDER BY e.name ASC")
    List<Exercise> findVisibleForUser(@Param("userId") Long userId);

    List<Exercise> findByIsDefaultTrue();

    @Query("SELECT CASE WHEN (" +
            "(SELECT COUNT(ws) FROM WorkoutSet ws WHERE ws.exercise.id = :exerciseId) > 0 OR " +
            "(SELECT COUNT(re) FROM RoutineExercise re WHERE re.exercise.id = :exerciseId) > 0 OR " +
            "(SELECT COUNT(c) FROM Challenge c WHERE c.targetExercise.id = :exerciseId) > 0" +
            ") THEN true ELSE false END")
    boolean isExerciseReferenced(@Param("exerciseId") Long exerciseId);
}
