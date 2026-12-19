package com.carvigym.api.auth.repository;

import com.carvigym.api.auth.entity.RefreshToken;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Optional;

public interface RefreshTokenRepository extends JpaRepository<RefreshToken, String> {

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT t FROM RefreshToken t JOIN FETCH t.user WHERE t.id = :id")
    Optional<RefreshToken> findByIdForUpdate(@Param("id") String id);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("UPDATE RefreshToken t SET t.revokedAt = :now WHERE t.familyId = :familyId AND t.revokedAt IS NULL")
    int revokeFamily(@Param("familyId") String familyId, @Param("now") LocalDateTime now);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("UPDATE RefreshToken t SET t.revokedAt = :now WHERE t.user.id = :userId AND t.revokedAt IS NULL")
    int revokeAllByUserId(@Param("userId") Long userId, @Param("now") LocalDateTime now);

    @Query("SELECT t.familyId FROM RefreshToken t " +
            "WHERE t.user.id = :userId AND t.revokedAt IS NULL AND t.usedAt IS NULL " +
            "AND t.expiresAt > :now AND t.maxExpiresAt > :now " +
            "GROUP BY t.familyId ORDER BY MIN(t.createdAt) ASC")
    List<String> findActiveFamilyIdsOldestFirst(@Param("userId") Long userId, @Param("now") LocalDateTime now);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM RefreshToken t " +
            "WHERE (" +
            "t.revokedAt IS NULL AND t.usedAt IS NULL " +
            "AND (t.expiresAt < :now OR t.maxExpiresAt < :now)" +
            ") OR (" +
            "(t.revokedAt IS NOT NULL OR t.usedAt IS NOT NULL) " +
            "AND t.maxExpiresAt < :now " +
            "AND (t.revokedAt IS NULL OR t.revokedAt < :retentionCutoff) " +
            "AND (t.usedAt IS NULL OR t.usedAt < :retentionCutoff)" +
            ")")
    void deleteExpiredAndStale(@Param("now") LocalDateTime now,
                               @Param("retentionCutoff") LocalDateTime retentionCutoff);

    default void deleteExpired(LocalDateTime now) {
        deleteExpiredAndStale(now, now.minusDays(7));
    }
}
