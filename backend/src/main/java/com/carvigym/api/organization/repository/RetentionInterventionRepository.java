package com.carvigym.api.organization.repository;

import com.carvigym.api.organization.entity.RetentionIntervention;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Optional;

public interface RetentionInterventionRepository extends JpaRepository<RetentionIntervention, Long> {

    @EntityGraph(attributePaths = {"user", "assignedStaff"})
    List<RetentionIntervention> findByOrganizationIdAndTriggeredAtAfterOrderByTriggeredAtDesc(
            Long organizationId, LocalDateTime since);

    boolean existsByOrganizationIdAndUserIdAndTriggeredAtAfter(
            Long organizationId, Long userId, LocalDateTime since);

    @EntityGraph(attributePaths = {"user", "organization"})
    Optional<RetentionIntervention> findByOrganizationIdAndOutcomeIgnoreCase(Long organizationId, String outcome);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT i FROM RetentionIntervention i WHERE i.organization.id = :orgId AND LOWER(i.outcome) = LOWER(:outcome)")
    Optional<RetentionIntervention> findByOrganizationIdAndOutcomeIgnoreCaseForUpdate(
            @Param("orgId") Long organizationId, @Param("outcome") String outcome);

    boolean existsByOrganizationIdAndOutcomeIgnoreCase(Long organizationId, String outcome);

    @EntityGraph(attributePaths = {"user", "organization"})
    List<RetentionIntervention> findByStatusInAndTriggeredAtAfter(List<String> statuses, LocalDateTime since);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM RetentionIntervention i WHERE i.organization.id = :orgId")
    void deleteByOrganizationId(@Param("orgId") Long orgId);
}
