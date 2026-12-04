package com.carvigym.api.organization.repository;

import com.carvigym.api.organization.entity.ClubAnnouncement;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;

public interface ClubAnnouncementRepository extends JpaRepository<ClubAnnouncement, Long> {
    @EntityGraph(attributePaths = {"author"})
    List<ClubAnnouncement> findTop15ByOrganizationIdOrderByPinnedDescCreatedAtDesc(Long organizationId);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM ClubAnnouncement a WHERE a.organization.id = :orgId")
    void deleteByOrganizationId(@Param("orgId") Long orgId);
}
