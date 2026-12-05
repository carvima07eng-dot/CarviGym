package com.carvigym.api.social.repository;

import com.carvigym.api.social.entity.UserBlock;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;
import java.util.Set;

public interface UserBlockRepository extends JpaRepository<UserBlock, Long> {

    boolean existsByBlockerIdAndBlockedId(Long blockerId, Long blockedId);

    Optional<UserBlock> findByBlockerIdAndBlockedId(Long blockerId, Long blockedId);

    @EntityGraph(attributePaths = "blocked")
    List<UserBlock> findByBlockerIdOrderByCreatedAtDesc(Long blockerId);

    @Query("SELECT CASE WHEN COUNT(b) > 0 THEN true ELSE false END FROM UserBlock b " +
            "WHERE (b.blocker.id = :u1 AND b.blocked.id = :u2) OR (b.blocker.id = :u2 AND b.blocked.id = :u1)")
    boolean isBlockedEitherWay(@Param("u1") Long u1, @Param("u2") Long u2);

    @Query("SELECT CASE WHEN b.blocker.id = :userId THEN b.blocked.id ELSE b.blocker.id END " +
            "FROM UserBlock b WHERE b.blocker.id = :userId OR b.blocked.id = :userId")
    Set<Long> findAllBlockedPeerIds(@Param("userId") Long userId);
}
