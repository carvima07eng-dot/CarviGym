package com.carvigym.api.organization.repository;

import com.carvigym.api.organization.entity.CoachingNote;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDateTime;
import java.util.Collection;
import java.util.List;
import java.util.Optional;

public interface CoachingNoteRepository extends JpaRepository<CoachingNote, Long> {

    @EntityGraph(attributePaths = {"author", "client"})
    List<CoachingNote> findByOrganizationIdAndClientIdOrderByPinnedDescCreatedAtDesc(Long organizationId, Long clientUserId);

    @EntityGraph(attributePaths = {"author", "client"})
    List<CoachingNote> findByOrganizationIdAndClientIdAndVisibilityOrderByPinnedDescCreatedAtDesc(
            Long organizationId, Long clientUserId, String visibility);

    @EntityGraph(attributePaths = {"author", "client"})
    List<CoachingNote> findByOrganizationIdOrderByPinnedDescCreatedAtDesc(Long organizationId);

    @EntityGraph(attributePaths = {"author", "client"})
    Optional<CoachingNote> findByIdAndOrganizationId(Long id, Long organizationId);

    @Query("SELECT n.client.id, COUNT(n) FROM CoachingNote n WHERE n.organization.id = :orgId " +
            "AND n.client.id IN :clientIds AND n.pinned = true GROUP BY n.client.id")
    List<Object[]> countPinnedByClients(@Param("orgId") Long orgId, @Param("clientIds") Collection<Long> clientIds);

    @Query("SELECT n.author.id, COUNT(n) FROM CoachingNote n WHERE n.organization.id = :orgId " +
            "AND n.createdAt >= :since GROUP BY n.author.id")
    List<Object[]> countByAuthorSince(@Param("orgId") Long orgId, @Param("since") LocalDateTime since);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM CoachingNote n WHERE n.organization.id = :orgId")
    void deleteByOrganizationId(@Param("orgId") Long orgId);
}
