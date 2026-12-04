package com.carvigym.api.gamification.repository;

import com.carvigym.api.gamification.entity.ChallengeParticipant;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.Collection;
import java.util.List;
import java.util.Optional;

public interface ChallengeParticipantRepository extends JpaRepository<ChallengeParticipant, Long> {

    boolean existsByChallengeIdAndUserId(Long challengeId, Long userId);

    Optional<ChallengeParticipant> findByChallengeIdAndUserId(Long challengeId, Long userId);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT cp FROM ChallengeParticipant cp WHERE cp.id = :id")
    Optional<ChallengeParticipant> findByIdForUpdate(@Param("id") Long id);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT cp FROM ChallengeParticipant cp WHERE cp.challenge.id = :challengeId ORDER BY cp.id ASC")
    List<ChallengeParticipant> findByChallengeIdOrderByIdAscForUpdate(@Param("challengeId") Long challengeId);

    @EntityGraph(attributePaths = "user")
    List<ChallengeParticipant> findByChallengeIdOrderByCurrentValueDesc(Long challengeId);

    List<ChallengeParticipant> findByUserId(Long userId);

    @EntityGraph(attributePaths = {"challenge", "challenge.targetExercise", "challenge.organization"})
    List<ChallengeParticipant> findByUserIdAndChallengeIsActiveTrue(Long userId);

    List<ChallengeParticipant> findByUserIdAndChallengeIdIn(Long userId, Collection<Long> challengeIds);

    long countByChallengeId(Long challengeId);

    @Query("SELECT cp.challenge.id, COUNT(cp) FROM ChallengeParticipant cp " +
            "WHERE cp.challenge.id IN :challengeIds GROUP BY cp.challenge.id")
    List<Object[]> countByChallengeIds(@Param("challengeIds") Collection<Long> challengeIds);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM ChallengeParticipant cp WHERE cp.challenge.id IN (SELECT c.id FROM Challenge c WHERE c.organization.id = :orgId)")
    void deleteByOrganizationId(@Param("orgId") Long orgId);
}
