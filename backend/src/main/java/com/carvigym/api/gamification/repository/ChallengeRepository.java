package com.carvigym.api.gamification.repository;

import com.carvigym.api.gamification.entity.Challenge;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface ChallengeRepository extends JpaRepository<Challenge, Long> {

    @EntityGraph(attributePaths = {"targetExercise", "createdBy", "organization"})
    @Query("SELECT c FROM Challenge c WHERE c.isActive = true ORDER BY c.endDate ASC")
    List<Challenge> findActiveChallenges();

    @EntityGraph(attributePaths = {"targetExercise", "createdBy", "organization"})
    List<Challenge> findByOrganizationIdOrderByIsActiveDescEndDateAsc(Long organizationId);

    @EntityGraph(attributePaths = {"targetExercise", "createdBy", "organization"})
    Optional<Challenge> findByIdAndOrganizationId(Long id, Long organizationId);

    List<Challenge> findByIsActiveTrue();

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM Challenge c WHERE c.organization.id = :orgId")
    void deleteByOrganizationId(@Param("orgId") Long orgId);
}
