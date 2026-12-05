package com.carvigym.api.organization.repository;

import com.carvigym.api.organization.entity.GymCheckIn;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDateTime;
import java.util.Collection;
import java.util.List;
import java.util.Optional;

public interface GymCheckInRepository extends JpaRepository<GymCheckIn, Long> {

    @EntityGraph(attributePaths = {"user"})
    List<GymCheckIn> findTop30ByOrganizationIdOrderByCheckedInAtDesc(Long organizationId);

    @Query("SELECT COUNT(DISTINCT c.user.id) FROM GymCheckIn c WHERE c.organization.id = :orgId " +
            "AND c.checkedInAt >= :since AND c.checkedOutAt IS NULL")
    long countActiveOccupancy(@Param("orgId") Long orgId, @Param("since") LocalDateTime since);

    @Query("SELECT c.organization.id, COUNT(DISTINCT c.user.id) FROM GymCheckIn c " +
            "WHERE c.organization.id IN :orgIds AND c.checkedInAt >= :since AND c.checkedOutAt IS NULL " +
            "GROUP BY c.organization.id")
    List<Object[]> countActiveOccupancyByOrgIds(@Param("orgIds") Collection<Long> orgIds,
                                                @Param("since") LocalDateTime since);

    @Query("SELECT COUNT(c) FROM GymCheckIn c WHERE c.organization.id = :orgId AND c.checkedInAt >= :since")
    long countSince(@Param("orgId") Long orgId, @Param("since") LocalDateTime since);

    @Query("SELECT c FROM GymCheckIn c WHERE c.organization.id = :orgId AND c.checkedInAt >= :since ORDER BY c.checkedInAt DESC")
    List<GymCheckIn> findSince(@Param("orgId") Long orgId, @Param("since") LocalDateTime since);

    @Query("SELECT c.user.id, MAX(c.checkedInAt), COUNT(c) FROM GymCheckIn c " +
            "WHERE c.organization.id = :orgId AND c.checkedInAt >= :since GROUP BY c.user.id")
    List<Object[]> summarizeByUserSince(@Param("orgId") Long orgId, @Param("since") LocalDateTime since);

    @Query("SELECT c.user.id, MAX(c.checkedInAt) FROM GymCheckIn c " +
            "WHERE c.organization.id = :orgId GROUP BY c.user.id")
    List<Object[]> findLastCheckInEverByOrg(@Param("orgId") Long orgId);

    @Query("SELECT c.user.id, MAX(c.checkedInAt), COUNT(c) FROM GymCheckIn c " +
            "WHERE c.organization.id = :orgId AND c.user.id = :userId AND c.checkedInAt >= :since GROUP BY c.user.id")
    List<Object[]> summarizeSingleUserSince(@Param("orgId") Long orgId,
                                            @Param("userId") Long userId,
                                            @Param("since") LocalDateTime since);

    @Query("SELECT MAX(c.checkedInAt) FROM GymCheckIn c WHERE c.organization.id = :orgId AND c.user.id = :userId")
    LocalDateTime findLastCheckInEver(@Param("orgId") Long orgId, @Param("userId") Long userId);

    @Query("SELECT c FROM GymCheckIn c WHERE c.organization.id = :orgId AND c.user.id = :userId " +
            "AND c.checkedOutAt IS NULL AND c.checkedInAt >= :since ORDER BY c.checkedInAt DESC")
    List<GymCheckIn> findRecentOpenCheckIns(@Param("orgId") Long orgId,
                                            @Param("userId") Long userId,
                                            @Param("since") LocalDateTime since);

    @Query("SELECT c FROM GymCheckIn c WHERE c.organization.id = :orgId AND c.user.id = :userId " +
            "AND c.checkedInAt >= :since ORDER BY c.checkedInAt DESC")
    List<GymCheckIn> findRecentAnyCheckIns(@Param("orgId") Long orgId,
                                           @Param("userId") Long userId,
                                           @Param("since") LocalDateTime since);

    @Query("SELECT c FROM GymCheckIn c WHERE c.organization.id = :orgId AND c.user.id = :userId " +
            "AND c.method = 'SELF' AND c.checkedInAt >= :since ORDER BY c.checkedInAt DESC")
    List<GymCheckIn> findRecentSelfCheckIns(@Param("orgId") Long orgId,
                                            @Param("userId") Long userId,
                                            @Param("since") LocalDateTime since);

    @Query("SELECT COUNT(c) FROM GymCheckIn c WHERE c.organization.id = :orgId AND c.user.id = :userId " +
            "AND c.method = 'SELF' AND c.checkedInAt >= :since")
    long countSelfCheckInsSince(@Param("orgId") Long orgId,
                                @Param("userId") Long userId,
                                @Param("since") LocalDateTime since);

    @Query("SELECT c.user.id, MAX(c.checkedInAt) FROM GymCheckIn c " +
            "WHERE c.organization.id = :orgId AND c.checkedInAt >= :since AND c.checkedOutAt IS NULL " +
            "GROUP BY c.user.id")
    List<Object[]> findActiveOpenCheckInsByOrg(@Param("orgId") Long orgId,
                                               @Param("since") LocalDateTime since);

    List<GymCheckIn> findByOrganizationIdAndUserIdAndCheckedInAtAfterOrderByCheckedInAtDesc(
            Long organizationId, Long userId, LocalDateTime since);

    @Modifying(flushAutomatically = true)
    @Query("UPDATE GymCheckIn c SET c.checkedOutAt = :now " +
            "WHERE c.organization.id = :orgId AND c.user.id = :userId AND c.checkedOutAt IS NULL")
    int closeAllOpenCheckIns(@Param("orgId") Long orgId,
                             @Param("userId") Long userId,
                             @Param("now") LocalDateTime now);

    @Query("SELECT c.user.id, COUNT(c) FROM GymCheckIn c " +
            "WHERE c.organization.id = :orgId AND c.user.id IN :userIds " +
            "AND c.checkedInAt >= :start AND c.checkedInAt < :end GROUP BY c.user.id")
    List<Object[]> countByUsersBetween(@Param("orgId") Long orgId,
                                       @Param("userIds") Collection<Long> userIds,
                                       @Param("start") LocalDateTime start,
                                       @Param("end") LocalDateTime end);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM GymCheckIn c WHERE c.organization.id = :orgId")
    void deleteByOrganizationId(@Param("orgId") Long orgId);
}
