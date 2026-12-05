package com.carvigym.api.gamification.repository;

import com.carvigym.api.gamification.entity.ChallengeParticipant;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDate;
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

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT cp FROM ChallengeParticipant cp WHERE cp.user.id = :userId AND cp.challenge.isActive = true ORDER BY cp.challenge.id ASC, cp.id ASC")
    List<ChallengeParticipant> findByUserIdAndChallengeIsActiveTrueOrderByChallengeIdAscIdAscForUpdate(@Param("userId") Long userId);

    /** Scalar check (loads ZERO entities into L1 cache before FOR UPDATE!). */
    @Query("SELECT CASE WHEN COUNT(cp) > 0 THEN true ELSE false END FROM ChallengeParticipant cp " +
            "WHERE cp.user.id = :userId AND cp.challenge.isActive = true " +
            "AND cp.challenge.scope = com.carvigym.api.gamification.entity.ChallengeScope.ORGANIZATION " +
            "AND cp.challenge.targetMetric IN :metrics " +
            "AND cp.challenge.startDate <= :today AND cp.challenge.endDate >= :today")
    boolean existsActiveOrgChallengeForUserAndMetrics(@Param("userId") Long userId,
                                                      @Param("metrics") Collection<String> metrics,
                                                      @Param("today") LocalDate today);

    /** Scalar check (loads ZERO entities into L1 cache before FOR UPDATE!). */
    @Query("SELECT CASE WHEN COUNT(cp) > 0 THEN true ELSE false END FROM ChallengeParticipant cp " +
            "WHERE cp.user.id = :userId AND cp.challenge.isActive = true " +
            "AND cp.challenge.scope = com.carvigym.api.gamification.entity.ChallengeScope.ORGANIZATION " +
            "AND cp.challenge.organization.id = :orgId " +
            "AND cp.challenge.targetMetric = :metric " +
            "AND cp.challenge.startDate <= :today AND cp.challenge.endDate >= :today")
    boolean existsActiveOrgChallengeForOrgUserAndMetric(@Param("orgId") Long orgId,
                                                        @Param("userId") Long userId,
                                                        @Param("metric") String metric,
                                                        @Param("today") LocalDate today);

    List<ChallengeParticipant> findByUserIdAndChallengeIdIn(Long userId, Collection<Long> challengeIds);

    long countByChallengeId(Long challengeId);

    @Query("SELECT cp.challenge.id, COUNT(cp) FROM ChallengeParticipant cp " +
            "WHERE cp.challenge.id IN :challengeIds GROUP BY cp.challenge.id")
    List<Object[]> countByChallengeIds(@Param("challengeIds") Collection<Long> challengeIds);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM ChallengeParticipant cp WHERE cp.challenge.id IN (SELECT c.id FROM Challenge c WHERE c.organization.id = :orgId)")
    void deleteByOrganizationId(@Param("orgId") Long orgId);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM ChallengeParticipant cp WHERE cp.user.id = :userId AND cp.challenge.id IN (SELECT c.id FROM Challenge c WHERE c.organization.id = :orgId)")
    void deleteByOrganizationIdAndUserId(@Param("orgId") Long orgId, @Param("userId") Long userId);
}
