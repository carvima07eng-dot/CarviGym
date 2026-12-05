package com.carvigym.api.routine.repository;

import com.carvigym.api.routine.entity.Routine;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.Collection;
import java.util.List;

public interface RoutineRepository extends JpaRepository<Routine, Long> {

    Page<Routine> findByCreatorIdAndIsClubTemplateFalseOrderByCreatedAtDesc(Long creatorId, Pageable pageable);

    Page<Routine> findByCreatorIdOrderByCreatedAtDesc(Long creatorId, Pageable pageable);

    @EntityGraph(attributePaths = {"creator", "organization", "exercises", "exercises.exercise"})
    List<Routine> findByOrganizationIdAndIsClubTemplateTrueOrderByCreatedAtDesc(Long organizationId);

    @EntityGraph(attributePaths = {"creator", "assignedByUser", "assignedByOrg", "exercises", "exercises.exercise"})
    List<Routine> findByCreatorIdAndAssignedByOrgIdOrderByAssignedAtDesc(Long creatorId, Long assignedByOrgId);

    @Query("SELECT r FROM Routine r JOIN FETCH r.creator " +
            "WHERE r.creator.id IN :creatorIds AND r.assignedByOrg.id = :orgId " +
            "ORDER BY r.assignedAt DESC")
    List<Routine> findByCreatorIdsAndAssignedByOrgIdOrderByAssignedAtDesc(
            @Param("creatorIds") Collection<Long> creatorIds,
            @Param("orgId") Long assignedByOrgId);

    @EntityGraph(attributePaths = {"creator", "assignedByUser", "assignedByOrg"})
    List<Routine> findByCreatorIdAndAssignedByOrgIsNotNullOrderByAssignedAtDesc(Long creatorId);

    @Query("SELECT r FROM Routine r WHERE r.isPublic = true AND r.isClubTemplate = false AND " +
            "(:searchPattern IS NULL OR LOWER(r.name) LIKE :searchPattern ESCAPE '!') " +
            "ORDER BY r.timesImported DESC")
    Page<Routine> findPublicRoutines(@Param("searchPattern") String searchPattern, Pageable pageable);

    long countBySourceRoutineId(Long sourceRoutineId);

    @Modifying
    @Query("UPDATE Routine r SET r.timesImported = r.timesImported + 1 WHERE r.id = :id")
    void incrementTimesImported(@Param("id") Long id);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("UPDATE Routine r SET r.organization = null, r.isClubTemplate = false WHERE r.organization.id = :orgId")
    void clearOrganizationTemplates(@Param("orgId") Long orgId);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("UPDATE Routine r SET r.assignedByOrg = null WHERE r.assignedByOrg.id = :orgId")
    void clearAssignedByOrg(@Param("orgId") Long orgId);
}
