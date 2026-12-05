package com.carvigym.api.organization.repository;

import com.carvigym.api.organization.entity.MembershipStatus;
import com.carvigym.api.organization.entity.OrganizationMember;
import com.carvigym.api.organization.entity.OrganizationRole;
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

public interface OrganizationMemberRepository extends JpaRepository<OrganizationMember, Long> {

    @EntityGraph(attributePaths = {"organization", "user", "assignedCoach"})
    @Query("SELECT m FROM OrganizationMember m WHERE m.user.id = :userId " +
            "AND m.membershipStatus <> com.carvigym.api.organization.entity.MembershipStatus.LEFT " +
            "ORDER BY m.joinedAt DESC")
    List<OrganizationMember> findActiveByUserIdOrderByJoinedAtDesc(@Param("userId") Long userId);

    @EntityGraph(attributePaths = {"organization", "user", "assignedCoach"})
    List<OrganizationMember> findByUserIdOrderByJoinedAtDesc(Long userId);

    @EntityGraph(attributePaths = {"organization", "user", "assignedCoach"})
    @Query("SELECT m FROM OrganizationMember m WHERE m.organization.id = :orgId " +
            "AND m.membershipStatus <> com.carvigym.api.organization.entity.MembershipStatus.LEFT " +
            "ORDER BY m.joinedAt ASC")
    List<OrganizationMember> findByOrganizationIdOrderByJoinedAtAsc(@Param("orgId") Long organizationId);

    @EntityGraph(attributePaths = {"organization", "user", "assignedCoach"})
    Optional<OrganizationMember> findByOrganizationIdAndUserId(Long organizationId, Long userId);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT m FROM OrganizationMember m WHERE m.organization.id = :orgId AND m.user.id = :userId")
    Optional<OrganizationMember> findByOrganizationIdAndUserIdForUpdate(@Param("orgId") Long organizationId,
                                                                        @Param("userId") Long userId);

    List<OrganizationMember> findByOrganizationIdAndUserIdIn(Long organizationId, Collection<Long> userIds);

    @EntityGraph(attributePaths = {"organization", "user", "assignedCoach"})
    Optional<OrganizationMember> findByOrganizationIdAndPassToken(Long organizationId, String passToken);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT m FROM OrganizationMember m WHERE m.organization.id = :orgId AND m.passToken = :passToken")
    Optional<OrganizationMember> findByOrganizationIdAndPassTokenForUpdate(@Param("orgId") Long organizationId,
                                                                           @Param("passToken") String passToken);

    @EntityGraph(attributePaths = {"organization", "user", "assignedCoach"})
    Optional<OrganizationMember> findByOrganizationIdAndPassTokenIgnoreCase(Long organizationId, String passToken);

    @Query("SELECT CASE WHEN COUNT(m) > 0 THEN true ELSE false END FROM OrganizationMember m " +
            "WHERE m.organization.id = :orgId AND m.user.id = :userId " +
            "AND m.membershipStatus IN (com.carvigym.api.organization.entity.MembershipStatus.ACTIVE, " +
            "com.carvigym.api.organization.entity.MembershipStatus.TRIAL)")
    boolean existsByOrganizationIdAndUserId(@Param("orgId") Long organizationId, @Param("userId") Long userId);

    @Query("SELECT CASE WHEN COUNT(m) > 0 THEN true ELSE false END FROM OrganizationMember m " +
            "WHERE m.organization.id = :orgId AND m.user.id = :userId " +
            "AND m.role IN :roles AND m.membershipStatus = com.carvigym.api.organization.entity.MembershipStatus.ACTIVE")
    boolean existsActiveStaff(@Param("orgId") Long organizationId,
                              @Param("userId") Long userId,
                              @Param("roles") Collection<OrganizationRole> roles);

    @Query("SELECT CASE WHEN COUNT(m1) > 0 THEN true ELSE false END " +
            "FROM OrganizationMember m1, OrganizationMember m2 " +
            "WHERE m1.organization.id = m2.organization.id " +
            "AND m1.user.id = :u1 AND m2.user.id = :u2 " +
            "AND m1.membershipStatus IN (com.carvigym.api.organization.entity.MembershipStatus.ACTIVE, com.carvigym.api.organization.entity.MembershipStatus.TRIAL) " +
            "AND m2.membershipStatus IN (com.carvigym.api.organization.entity.MembershipStatus.ACTIVE, com.carvigym.api.organization.entity.MembershipStatus.TRIAL)")
    boolean shareActiveOrganization(@Param("u1") Long u1, @Param("u2") Long u2);

    @Query("SELECT CASE WHEN COUNT(staff) > 0 THEN true ELSE false END " +
            "FROM OrganizationMember staff, OrganizationMember peer " +
            "WHERE staff.organization.id = peer.organization.id " +
            "AND staff.role IN (com.carvigym.api.organization.entity.OrganizationRole.OWNER, " +
            "com.carvigym.api.organization.entity.OrganizationRole.ADMIN, " +
            "com.carvigym.api.organization.entity.OrganizationRole.COACH) " +
            "AND staff.membershipStatus = com.carvigym.api.organization.entity.MembershipStatus.ACTIVE " +
            "AND ((staff.user.id = :senderId AND peer.user.id = :receiverId " +
            "      AND peer.membershipStatus NOT IN (com.carvigym.api.organization.entity.MembershipStatus.LEFT, " +
            "          com.carvigym.api.organization.entity.MembershipStatus.PENDING)) " +
            "  OR (staff.user.id = :receiverId AND peer.user.id = :senderId " +
            "      AND peer.membershipStatus IN (com.carvigym.api.organization.entity.MembershipStatus.ACTIVE, " +
            "          com.carvigym.api.organization.entity.MembershipStatus.TRIAL)))")
    boolean hasSharedActiveOrgCoachRelationship(@Param("senderId") Long senderId, @Param("receiverId") Long receiverId);

    @Query("SELECT m.organization.id FROM OrganizationMember m WHERE m.user.id = :userId " +
            "AND m.membershipStatus IN (com.carvigym.api.organization.entity.MembershipStatus.ACTIVE, " +
            "com.carvigym.api.organization.entity.MembershipStatus.TRIAL)")
    List<Long> findActiveOrganizationIdsByUserId(@Param("userId") Long userId);

    @Query("SELECT COUNT(m) FROM OrganizationMember m WHERE m.organization.id = :orgId " +
            "AND m.membershipStatus <> com.carvigym.api.organization.entity.MembershipStatus.LEFT")
    long countByOrganizationId(@Param("orgId") Long organizationId);

    @Query("SELECT COUNT(m) FROM OrganizationMember m WHERE m.organization.id = :orgId " +
            "AND m.role = com.carvigym.api.organization.entity.OrganizationRole.MEMBER " +
            "AND m.membershipStatus IN (com.carvigym.api.organization.entity.MembershipStatus.ACTIVE, " +
            "com.carvigym.api.organization.entity.MembershipStatus.TRIAL)")
    long countActiveMemberSeats(@Param("orgId") Long organizationId);

    @Query("SELECT COUNT(m) FROM OrganizationMember m WHERE m.organization.id = :orgId " +
            "AND m.role IN (com.carvigym.api.organization.entity.OrganizationRole.OWNER, " +
            "com.carvigym.api.organization.entity.OrganizationRole.ADMIN, " +
            "com.carvigym.api.organization.entity.OrganizationRole.COACH) " +
            "AND m.membershipStatus = com.carvigym.api.organization.entity.MembershipStatus.ACTIVE")
    long countActiveStaffSeats(@Param("orgId") Long organizationId);

    @Query("SELECT COUNT(m) FROM OrganizationMember m WHERE m.organization.id = :orgId " +
            "AND m.assignedCoach.id = :coachUserId " +
            "AND m.membershipStatus <> com.carvigym.api.organization.entity.MembershipStatus.LEFT")
    long countAssignedClients(@Param("orgId") Long organizationId, @Param("coachUserId") Long coachUserId);

    @Query("SELECT m.organization.id, COUNT(m) FROM OrganizationMember m " +
            "WHERE m.organization.id IN :orgIds " +
            "AND m.membershipStatus <> com.carvigym.api.organization.entity.MembershipStatus.LEFT " +
            "GROUP BY m.organization.id")
    List<Object[]> countActiveMembersByOrgIds(@Param("orgIds") Collection<Long> orgIds);

    @Query("SELECT m FROM OrganizationMember m WHERE m.user.id = :userId " +
            "AND m.membershipStatus IN (com.carvigym.api.organization.entity.MembershipStatus.ACTIVE, " +
            "com.carvigym.api.organization.entity.MembershipStatus.TRIAL) " +
            "AND (m.targetCalories IS NOT NULL OR m.targetProteinG IS NOT NULL) " +
            "ORDER BY m.lastCoachCheckinAt DESC NULLS LAST, m.joinedAt DESC")
    List<OrganizationMember> findCoachMacroTargetsForUser(@Param("userId") Long userId);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("UPDATE OrganizationMember m SET m.assignedCoach = null " +
            "WHERE m.organization.id = :orgId AND m.assignedCoach.id = :coachUserId")
    void clearAssignedCoach(@Param("orgId") Long orgId, @Param("coachUserId") Long coachUserId);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("UPDATE OrganizationMember m SET m.membershipStatus = com.carvigym.api.organization.entity.MembershipStatus.EXPIRED " +
            "WHERE m.membershipStatus IN (com.carvigym.api.organization.entity.MembershipStatus.ACTIVE, " +
            "com.carvigym.api.organization.entity.MembershipStatus.TRIAL) " +
            "AND m.role = com.carvigym.api.organization.entity.OrganizationRole.MEMBER " +
            "AND m.renewalDate IS NOT NULL AND m.renewalDate < :today " +
            "AND m.organization.isDemo = false")
    int expireOverdueMemberships(@Param("today") LocalDate today);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM OrganizationMember m WHERE m.organization.id = :orgId")
    void deleteByOrganizationId(@Param("orgId") Long orgId);
}
