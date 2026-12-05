package com.carvigym.api.organization.repository;

import com.carvigym.api.organization.entity.ClubWaiverTemplate;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.Optional;

public interface ClubWaiverTemplateRepository extends JpaRepository<ClubWaiverTemplate, Long> {

    Optional<ClubWaiverTemplate> findFirstByOrganizationIdAndActiveTrueOrderByVersionNumberDesc(Long organizationId);

    @Query("SELECT COALESCE(MAX(t.versionNumber), 0) FROM ClubWaiverTemplate t WHERE t.organization.id = :orgId")
    int findMaxVersionNumber(@Param("orgId") Long orgId);

    @Modifying(flushAutomatically = true)
    @Query("UPDATE ClubWaiverTemplate t SET t.active = false WHERE t.organization.id = :orgId AND t.active = true")
    void deactivateAllForOrganization(@Param("orgId") Long orgId);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM ClubWaiverTemplate t WHERE t.organization.id = :orgId")
    void deleteByOrganizationId(@Param("orgId") Long orgId);
}
