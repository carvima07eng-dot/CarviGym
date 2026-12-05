package com.carvigym.api.organization.repository;

import com.carvigym.api.organization.entity.ClubAnnouncementRead;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.Collection;
import java.util.List;
import java.util.Set;

public interface ClubAnnouncementReadRepository extends JpaRepository<ClubAnnouncementRead, Long> {

    boolean existsByAnnouncementIdAndUserId(Long announcementId, Long userId);

    @Query("SELECT r.announcement.id FROM ClubAnnouncementRead r WHERE r.user.id = :userId AND r.announcement.id IN :announcementIds")
    Set<Long> findReadAnnouncementIdsByUser(@Param("userId") Long userId, @Param("announcementIds") Collection<Long> announcementIds);

    @Query("SELECT r.announcement.id, COUNT(r) FROM ClubAnnouncementRead r WHERE r.announcement.id IN :announcementIds GROUP BY r.announcement.id")
    List<Object[]> countReadsByAnnouncementIds(@Param("announcementIds") Collection<Long> announcementIds);

    long countByAnnouncementId(Long announcementId);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM ClubAnnouncementRead r WHERE r.announcement.id = :announcementId")
    void deleteByAnnouncementId(@Param("announcementId") Long announcementId);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM ClubAnnouncementRead r WHERE r.announcement.id IN (SELECT a.id FROM ClubAnnouncement a WHERE a.organization.id = :orgId)")
    void deleteByOrganizationId(@Param("orgId") Long orgId);
}
