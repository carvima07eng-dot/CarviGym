package com.carvigym.api.organization.repository;

import com.carvigym.api.organization.entity.MemberWaiverAcceptance;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface MemberWaiverAcceptanceRepository extends JpaRepository<MemberWaiverAcceptance, Long> {

    @EntityGraph(attributePaths = {"user", "waiverTemplate"})
    Optional<MemberWaiverAcceptance> findFirstByOrganizationIdAndUserIdOrderByAcceptedAtDesc(Long organizationId, Long userId);

    @EntityGraph(attributePaths = {"user", "waiverTemplate"})
    List<MemberWaiverAcceptance> findByOrganizationIdOrderByAcceptedAtDesc(Long organizationId);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM MemberWaiverAcceptance a WHERE a.organization.id = :orgId")
    void deleteByOrganizationId(@Param("orgId") Long orgId);
}
