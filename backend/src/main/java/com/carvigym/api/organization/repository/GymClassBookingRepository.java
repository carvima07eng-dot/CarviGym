package com.carvigym.api.organization.repository;

import com.carvigym.api.organization.entity.BookingStatus;
import com.carvigym.api.organization.entity.GymClassBooking;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDateTime;
import java.util.Collection;
import java.util.List;
import java.util.Optional;

public interface GymClassBookingRepository extends JpaRepository<GymClassBooking, Long> {
    Optional<GymClassBooking> findByGymClassIdAndUserId(Long gymClassId, Long userId);

    long countByGymClassIdAndStatusIn(Long gymClassId, Collection<BookingStatus> statuses);

    List<GymClassBooking> findByGymClassIdAndStatusOrderByBookedAtAsc(Long gymClassId, BookingStatus status);

    @EntityGraph(attributePaths = {"user"})
    List<GymClassBooking> findByGymClassIdOrderByBookedAtAsc(Long gymClassId);

    List<GymClassBooking> findByGymClassIdInAndStatusIn(Collection<Long> gymClassIds, Collection<BookingStatus> statuses);

    @Query("SELECT b FROM GymClassBooking b JOIN FETCH b.gymClass WHERE b.user.id = :userId AND b.gymClass.organization.id = :orgId ORDER BY b.gymClass.id ASC")
    List<GymClassBooking> findByOrganizationIdAndUserId(@Param("orgId") Long orgId, @Param("userId") Long userId);

    @Query("SELECT b FROM GymClassBooking b JOIN FETCH b.gymClass WHERE b.user.id = :userId AND b.gymClass.organization.id = :orgId AND b.bookedAt >= :since ORDER BY b.bookedAt DESC")
    List<GymClassBooking> findByOrganizationIdAndUserIdAndBookedAtAfter(
            @Param("orgId") Long orgId,
            @Param("userId") Long userId,
            @Param("since") LocalDateTime since);

    @EntityGraph(attributePaths = {"gymClass", "gymClass.organization"})
    @Query("SELECT b FROM GymClassBooking b WHERE b.user.id = :userId " +
            "AND b.status = com.carvigym.api.organization.entity.BookingStatus.CONFIRMED " +
            "AND b.gymClass.cancelled = false AND b.gymClass.startTime >= :after " +
            "ORDER BY b.gymClass.startTime ASC")
    List<GymClassBooking> findUpcomingConfirmedForUser(@Param("userId") Long userId, @Param("after") LocalDateTime after);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM GymClassBooking b WHERE b.gymClass.id IN (SELECT c.id FROM GymClass c WHERE c.organization.id = :orgId)")
    void deleteByOrganizationId(@Param("orgId") Long orgId);
}
