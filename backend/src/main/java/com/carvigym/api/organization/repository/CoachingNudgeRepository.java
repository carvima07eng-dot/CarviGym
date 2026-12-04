package com.carvigym.api.organization.repository;

import com.carvigym.api.organization.entity.CoachingNudge;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDateTime;
import java.util.List;

public interface CoachingNudgeRepository extends JpaRepository<CoachingNudge, Long> {

    @EntityGraph(attributePaths = {"sender", "client"})
    List<CoachingNudge> findTop15ByOrganizationIdAndClientIdOrderByCreatedAtDesc(Long organizationId, Long clientUserId);

    @Query("SELECT n.sender.id, COUNT(n) FROM CoachingNudge n WHERE n.organization.id = :orgId " +
            "AND n.createdAt >= :since GROUP BY n.sender.id")
    List<Object[]> countBySenderSince(@Param("orgId") Long orgId, @Param("since") LocalDateTime since);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM CoachingNudge n WHERE n.organization.id = :orgId")
    void deleteByOrganizationId(@Param("orgId") Long orgId);
}
