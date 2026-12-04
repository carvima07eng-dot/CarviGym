package com.carvigym.api.social.repository;

import com.carvigym.api.social.entity.Follow;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.Collection;
import java.util.List;
import java.util.Optional;
import java.util.Set;

public interface FollowRepository extends JpaRepository<Follow, Long> {
    boolean existsByFollowerIdAndFollowedId(Long followerId, Long followedId);
    Optional<Follow> findByFollowerIdAndFollowedId(Long followerId, Long followedId);

    @EntityGraph(attributePaths = "follower")
    Page<Follow> findByFollowedId(Long followedId, Pageable pageable);

    @EntityGraph(attributePaths = "followed")
    Page<Follow> findByFollowerId(Long followerId, Pageable pageable);

    int countByFollowedId(Long followedId);
    int countByFollowerId(Long followerId);

    @Query("SELECT f.followed.id FROM Follow f WHERE f.follower.id = :userId")
    List<Long> findFollowedIds(@Param("userId") Long userId);

    @Query("SELECT f.followed.id FROM Follow f WHERE f.follower.id = :userId AND f.followed.id IN :candidateIds")
    Set<Long> findFollowedIdsIn(@Param("userId") Long userId, @Param("candidateIds") Collection<Long> candidateIds);
}
