package com.carvigym.api.gamification.repository;

import com.carvigym.api.gamification.entity.UserBadge;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;

public interface UserBadgeRepository extends JpaRepository<UserBadge, Long> {

    @EntityGraph(attributePaths = "badge")
    List<UserBadge> findByUserId(Long userId);

    boolean existsByUserIdAndBadgeId(Long userId, Long badgeId);

    boolean existsByUserIdAndBadgeCode(Long userId, String badgeCode);
}
