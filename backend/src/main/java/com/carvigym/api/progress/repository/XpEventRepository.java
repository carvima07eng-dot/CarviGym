package com.carvigym.api.progress.repository;

import com.carvigym.api.progress.entity.XpEvent;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDateTime;
import java.util.Collection;
import java.util.List;

public interface XpEventRepository extends JpaRepository<XpEvent, Long> {

    List<XpEvent> findByUserIdOrderByCreatedAtDesc(Long userId, Pageable pageable);

    @Query("SELECT COALESCE(SUM(e.amount), 0) FROM XpEvent e WHERE e.user.id = :userId " +
            "AND e.createdAt >= :start AND e.createdAt < :end")
    long sumByUserBetween(@Param("userId") Long userId,
                          @Param("start") LocalDateTime start,
                          @Param("end") LocalDateTime end);

    @Query("SELECT e.user.id, SUM(e.amount) FROM XpEvent e WHERE e.user.id IN :userIds " +
            "AND e.createdAt >= :start AND e.createdAt < :end GROUP BY e.user.id")
    List<Object[]> sumByUsersBetween(@Param("userIds") Collection<Long> userIds,
                                     @Param("start") LocalDateTime start,
                                     @Param("end") LocalDateTime end);

    boolean existsByUserIdAndDescriptionContainingAndCreatedAtGreaterThanEqual(
            Long userId, String fragment, LocalDateTime since);

    boolean existsByUserIdAndDescriptionContaining(Long userId, String fragment);

    boolean existsByUserIdAndEventKey(Long userId, String eventKey);

    boolean existsByUserIdAndEventKeyAndCreatedAtGreaterThanEqual(
            Long userId, String eventKey, LocalDateTime since);
}
