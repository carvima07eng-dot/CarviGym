package com.carvigym.api.organization.repository;

import com.carvigym.api.organization.entity.PtSessionPack;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

public interface PtSessionPackRepository extends JpaRepository<PtSessionPack, Long> {

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT p FROM PtSessionPack p WHERE p.id = :id AND p.organization.id = :orgId")
    Optional<PtSessionPack> findByIdAndOrganizationIdForUpdate(@Param("id") Long id, @Param("orgId") Long orgId);

    @EntityGraph(attributePaths = {"user", "coach"})
    List<PtSessionPack> findByOrganizationIdOrderByCreatedAtDesc(Long organizationId);

    @EntityGraph(attributePaths = {"user", "coach"})
    List<PtSessionPack> findByOrganizationIdAndUserIdOrderByCreatedAtDesc(Long organizationId, Long userId);

    @Query("SELECT COALESCE(SUM(p.remainingCredits), 0) FROM PtSessionPack p " +
            "WHERE p.organization.id = :orgId AND p.user.id = :userId AND p.status = 'ACTIVE' " +
            "AND (p.expiresAt IS NULL OR p.expiresAt >= :today)")
    int sumActiveRemainingCredits(@Param("orgId") Long orgId,
                                  @Param("userId") Long userId,
                                  @Param("today") LocalDate today);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM PtSessionPack p WHERE p.organization.id = :orgId")
    void deleteByOrganizationId(@Param("orgId") Long orgId);
}
