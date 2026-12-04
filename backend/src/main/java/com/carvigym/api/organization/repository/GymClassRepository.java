package com.carvigym.api.organization.repository;

import com.carvigym.api.organization.entity.GymClass;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Optional;

public interface GymClassRepository extends JpaRepository<GymClass, Long> {
    List<GymClass> findByOrganizationIdAndCancelledFalseAndStartTimeAfterOrderByStartTimeAsc(
            Long organizationId, LocalDateTime after);

    Optional<GymClass> findByIdAndOrganizationId(Long id, Long organizationId);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT c FROM GymClass c WHERE c.id = :id AND c.organization.id = :orgId")
    Optional<GymClass> findByIdAndOrganizationIdForUpdate(@Param("id") Long id, @Param("orgId") Long orgId);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM GymClass c WHERE c.organization.id = :orgId")
    void deleteByOrganizationId(@Param("orgId") Long orgId);
}
