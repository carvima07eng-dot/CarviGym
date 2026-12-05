package com.carvigym.api.program.repository;

import com.carvigym.api.program.entity.ProgramDay;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.Optional;

public interface ProgramDayRepository extends JpaRepository<ProgramDay, Long> {
    Optional<ProgramDay> findByIdAndProgramId(Long id, Long programId);

    boolean existsByCompletedWorkoutId(Long workoutId);

    boolean existsByCompletedWorkoutIdAndIdNot(Long workoutId, Long dayId);

    long countByRoutineId(Long routineId);
}
