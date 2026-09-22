package com.carvigym.api.gamification.repository;

import com.carvigym.api.gamification.entity.Challenge;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;

import java.util.List;

public interface ChallengeRepository extends JpaRepository<Challenge, Long> {

    @Query("SELECT c FROM Challenge c WHERE c.isActive = true ORDER BY c.endDate ASC")
    List<Challenge> findActiveChallenges();

    List<Challenge> findByIsActiveTrue();
}
