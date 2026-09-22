package com.carvigym.api.gamification.repository;

import com.carvigym.api.gamification.entity.ChallengeParticipant;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface ChallengeParticipantRepository extends JpaRepository<ChallengeParticipant, Long> {

    boolean existsByChallengeIdAndUserId(Long challengeId, Long userId);

    Optional<ChallengeParticipant> findByChallengeIdAndUserId(Long challengeId, Long userId);

    List<ChallengeParticipant> findByChallengeIdOrderByCurrentValueDesc(Long challengeId);

    List<ChallengeParticipant> findByUserId(Long userId);
}
