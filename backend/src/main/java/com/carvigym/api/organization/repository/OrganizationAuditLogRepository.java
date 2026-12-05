package com.carvigym.api.organization.repository;

import com.carvigym.api.organization.entity.OrganizationAuditLog;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDateTime;
import java.util.List;

public interface OrganizationAuditLogRepository extends JpaRepository<OrganizationAuditLog, Long> {

    @EntityGraph(attributePaths = "actor")
    @Query("SELECT l FROM OrganizationAuditLog l WHERE l.organization.id = :orgId " +
            "AND l.createdAt >= :since ORDER BY l.createdAt DESC, l.id DESC")
    Page<OrganizationAuditLog> findRecentByOrg(@Param("orgId") Long orgId,
                                               @Param("since") LocalDateTime since,
                                               Pageable pageable);

    @EntityGraph(attributePaths = "actor")
    @Query("SELECT l FROM OrganizationAuditLog l WHERE l.organization.id = :orgId " +
            "AND l.createdAt >= :since AND l.action = :action ORDER BY l.createdAt DESC, l.id DESC")
    Page<OrganizationAuditLog> findRecentByOrgAndAction(@Param("orgId") Long orgId,
                                                        @Param("since") LocalDateTime since,
                                                        @Param("action") String action,
                                                        Pageable pageable);

    @EntityGraph(attributePaths = "actor")
    @Query("SELECT l FROM OrganizationAuditLog l WHERE l.organization.id = :orgId " +
            "AND l.createdAt >= :since AND l.actor.id = :actorUserId ORDER BY l.createdAt DESC, l.id DESC")
    Page<OrganizationAuditLog> findRecentByOrgAndActor(@Param("orgId") Long orgId,
                                                       @Param("since") LocalDateTime since,
                                                       @Param("actorUserId") Long actorUserId,
                                                       Pageable pageable);

    @EntityGraph(attributePaths = "actor")
    @Query("SELECT l FROM OrganizationAuditLog l WHERE l.organization.id = :orgId " +
            "AND l.createdAt >= :since AND l.action = :action AND l.actor.id = :actorUserId " +
            "ORDER BY l.createdAt DESC, l.id DESC")
    Page<OrganizationAuditLog> findRecentByOrgAndActionAndActor(@Param("orgId") Long orgId,
                                                                @Param("since") LocalDateTime since,
                                                                @Param("action") String action,
                                                                @Param("actorUserId") Long actorUserId,
                                                                Pageable pageable);

    @EntityGraph(attributePaths = "actor")
    @Query("SELECT l FROM OrganizationAuditLog l WHERE l.organization.id = :orgId " +
            "AND l.createdAt >= :since ORDER BY l.createdAt DESC, l.id DESC")
    List<OrganizationAuditLog> findExportByOrg(@Param("orgId") Long orgId,
                                               @Param("since") LocalDateTime since,
                                               Pageable pageable);

    @EntityGraph(attributePaths = "actor")
    @Query("SELECT l FROM OrganizationAuditLog l WHERE l.organization.id = :orgId " +
            "AND l.createdAt >= :since AND l.action = :action ORDER BY l.createdAt DESC, l.id DESC")
    List<OrganizationAuditLog> findExportByOrgAndAction(@Param("orgId") Long orgId,
                                                        @Param("since") LocalDateTime since,
                                                        @Param("action") String action,
                                                        Pageable pageable);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM OrganizationAuditLog l WHERE l.organization.id = :orgId")
    void deleteByOrganizationId(@Param("orgId") Long orgId);
}
