package com.carvigym.api.organization.repository;

import com.carvigym.api.organization.entity.RetentionPlaybook;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface RetentionPlaybookRepository extends JpaRepository<RetentionPlaybook, Long> {

    List<RetentionPlaybook> findByOrganizationIdOrderByTriggerTypeAsc(Long organizationId);

    Optional<RetentionPlaybook> findByOrganizationIdAndTriggerType(Long organizationId, String triggerType);

    List<RetentionPlaybook> findByActiveTrue();

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM RetentionPlaybook p WHERE p.organization.id = :orgId")
    void deleteByOrganizationId(@Param("orgId") Long orgId);
}
