package com.carvigym.api.organization.repository;

import com.carvigym.api.organization.entity.OrganizationQuoteRequest;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;

public interface OrganizationQuoteRequestRepository extends JpaRepository<OrganizationQuoteRequest, Long> {

    @EntityGraph(attributePaths = {"requestedBy"})
    List<OrganizationQuoteRequest> findByOrganizationIdOrderByCreatedAtDesc(Long organizationId);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("UPDATE OrganizationQuoteRequest q SET q.organization = null WHERE q.organization.id = :orgId")
    void clearOrganizationId(@Param("orgId") Long orgId);
}
