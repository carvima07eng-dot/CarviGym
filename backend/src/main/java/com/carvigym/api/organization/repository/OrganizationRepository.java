package com.carvigym.api.organization.repository;

import com.carvigym.api.organization.entity.Organization;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface OrganizationRepository extends JpaRepository<Organization, Long> {
    Optional<Organization> findByInviteCodeIgnoreCase(String inviteCode);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT o FROM Organization o WHERE o.id = :id")
    Optional<Organization> findByIdForUpdate(@Param("id") Long id);

    boolean existsBySlug(String slug);

    boolean existsByInviteCodeIgnoreCase(String inviteCode);

    List<Organization> findTop20ByIsPublicDirectoryTrueAndIsDemoFalseOrderByCreatedAtDesc();

    List<Organization> findByParentOrganizationIdOrderByCreatedAtAsc(Long parentOrganizationId);

    long countByParentOrganizationId(Long parentOrganizationId);

    long countByOwnerIdAndIsDemoTrue(Long ownerId);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("UPDATE Organization o SET o.parentOrganization = null WHERE o.parentOrganization.id = :orgId")
    void clearParentOrganization(@Param("orgId") Long orgId);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM Organization o WHERE o.id = :orgId")
    void deleteByIdDirect(@Param("orgId") Long orgId);
}
