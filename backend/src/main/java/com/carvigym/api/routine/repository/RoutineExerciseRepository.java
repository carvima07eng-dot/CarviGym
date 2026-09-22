package com.carvigym.api.routine.repository;

import com.carvigym.api.routine.entity.RoutineExercise;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;

public interface RoutineExerciseRepository extends JpaRepository<RoutineExercise, Long> {
    List<RoutineExercise> findByRoutineIdOrderByOrderIndex(Long routineId);
}
