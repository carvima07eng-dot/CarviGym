package com.carvigym.api.program.repository;

import com.carvigym.api.program.entity.TrainingProgram;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface TrainingProgramRepository extends JpaRepository<TrainingProgram, Long> {

    @EntityGraph(attributePaths = {"user", "organization", "assignedBy", "days", "days.routine", "days.completedWorkout"})
    List<TrainingProgram> findByUserIdOrderByActiveDescCreatedAtDesc(Long userId);

    Optional<TrainingProgram> findFirstByUserIdAndActiveTrueOrderByCreatedAtDesc(Long userId);

    @Query("SELECT p.id FROM TrainingProgram p WHERE p.user.id = :userId AND p.active = true ORDER BY p.createdAt DESC, p.id DESC")
    List<Long> findActiveProgramIdsByUserId(@Param("userId") Long userId);

    @EntityGraph(attributePaths = {"user", "organization", "assignedBy", "days", "days.routine", "days.completedWorkout"})
    Optional<TrainingProgram> findWithDetailsById(Long id);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT p FROM TrainingProgram p WHERE p.id = :id")
    Optional<TrainingProgram> findByIdForUpdate(@Param("id") Long id);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT p FROM TrainingProgram p WHERE p.user.id = :userId AND p.active = true ORDER BY p.id ASC")
    List<TrainingProgram> findActiveByUserIdForUpdate(@Param("userId") Long userId);

    List<TrainingProgram> findByUserIdAndActiveTrue(Long userId);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("UPDATE TrainingProgram p SET p.organization = null WHERE p.organization.id = :orgId")
    void clearOrganizationId(@Param("orgId") Long orgId);
}
