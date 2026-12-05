package com.carvigym.api.boss.repository;

import com.carvigym.api.boss.entity.BossDamageLog;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.Collection;
import java.util.List;

public interface BossDamageLogRepository extends JpaRepository<BossDamageLog, Long> {

    @Query("SELECT l FROM BossDamageLog l JOIN FETCH l.user " +
            "WHERE l.boss.id = :bossId AND l.user.isDemo = false ORDER BY l.createdAt DESC")
    List<BossDamageLog> findRecentByBossId(@Param("bossId") Long bossId, Pageable pageable);

    @Query("SELECT l FROM BossDamageLog l JOIN FETCH l.user " +
            "WHERE l.boss.id = :bossId AND l.user.id IN :userIds ORDER BY l.createdAt DESC")
    List<BossDamageLog> findRecentByBossIdAndUserIds(@Param("bossId") Long bossId,
                                                     @Param("userIds") Collection<Long> userIds,
                                                     Pageable pageable);

    @Query("SELECT COALESCE(SUM(l.damage), 0) FROM BossDamageLog l " +
            "WHERE l.boss.id = :bossId AND l.user.id IN :userIds")
    double sumDamageByBossIdAndUserIds(@Param("bossId") Long bossId, @Param("userIds") Collection<Long> userIds);

    @Query("SELECT l.user.id, l.user.username, l.user.displayName, l.user.profileImageUrl, " +
            "SUM(l.damage), COUNT(l), SUM(CASE WHEN l.isCritical = true THEN 1 ELSE 0 END) " +
            "FROM BossDamageLog l WHERE l.boss.id = :bossId AND l.user.isDemo = false " +
            "GROUP BY l.user.id, l.user.username, l.user.displayName, l.user.profileImageUrl " +
            "ORDER BY SUM(l.damage) DESC")
    List<Object[]> findLeaderboardByBossId(@Param("bossId") Long bossId, Pageable pageable);

    @Query("SELECT l.boss.id, COUNT(DISTINCT l.user.id), COALESCE(SUM(l.damage), 0.0) " +
            "FROM BossDamageLog l WHERE l.boss.id IN :bossIds AND l.user.isDemo = false " +
            "GROUP BY l.boss.id")
    List<Object[]> summarizeStatsByBossIds(@Param("bossIds") Collection<Long> bossIds);

    @Query("SELECT l.boss.id, COALESCE(SUM(l.damage), 0.0) " +
            "FROM BossDamageLog l WHERE l.boss.id IN :bossIds AND l.user.id = :userId " +
            "GROUP BY l.boss.id")
    List<Object[]> sumDamageByBossIdsAndUserId(@Param("bossIds") Collection<Long> bossIds,
                                               @Param("userId") Long userId);

    @Query("SELECT DISTINCT l.user.id FROM BossDamageLog l WHERE l.boss.id = :bossId AND l.user.isDemo = false")
    List<Long> findDistinctContributorIds(@Param("bossId") Long bossId);

    long countByUserId(Long userId);
}
