package com.carvigym.api.wellness.repository;

import com.carvigym.api.wellness.entity.DailyWellnessLog;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDate;
import java.util.Collection;
import java.util.List;
import java.util.Optional;

public interface DailyWellnessLogRepository extends JpaRepository<DailyWellnessLog, Long> {
    Optional<DailyWellnessLog> findByUserIdAndLogDate(Long userId, LocalDate logDate);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT l FROM DailyWellnessLog l WHERE l.user.id = :userId AND l.logDate = :logDate")
    Optional<DailyWellnessLog> findByUserIdAndLogDateForUpdate(@Param("userId") Long userId, @Param("logDate") LocalDate logDate);

    List<DailyWellnessLog> findByUserIdAndLogDateBetweenOrderByLogDateAsc(Long userId, LocalDate from, LocalDate to);

    Optional<DailyWellnessLog> findFirstByUserIdAndBodyWeightKgIsNotNullOrderByLogDateDesc(Long userId);

    Optional<DailyWellnessLog> findFirstByUserIdAndBodyWeightKgIsNotNullAndLogDateLessThanEqualOrderByLogDateDesc(
            Long userId, LocalDate date);

    List<DailyWellnessLog> findByUserIdInAndLogDateBetween(Collection<Long> userIds, LocalDate from, LocalDate to);

    List<DailyWellnessLog> findByUserIdInAndWellbeingCheckInLoggedTrueAndLogDateBetween(
            Collection<Long> userIds, LocalDate from, LocalDate to);

    @Query("SELECT l.user.id, COALESCE(SUM(l.steps), 0) FROM DailyWellnessLog l " +
            "WHERE l.user.id IN :userIds AND l.logDate >= :start AND l.logDate <= :end GROUP BY l.user.id")
    List<Object[]> sumStepsByUsersBetween(@Param("userIds") Collection<Long> userIds,
                                          @Param("start") LocalDate start,
                                          @Param("end") LocalDate end);

    @Query("SELECT l.user.id, COUNT(l) FROM DailyWellnessLog l " +
            "WHERE l.user.id IN :userIds AND l.wellbeingCheckInLogged = true " +
            "AND l.logDate >= :start AND l.logDate <= :end GROUP BY l.user.id")
    List<Object[]> countWellbeingCheckInsByUsersBetween(@Param("userIds") Collection<Long> userIds,
                                                        @Param("start") LocalDate start,
                                                        @Param("end") LocalDate end);

    long countByUserIdAndWellbeingCheckInLoggedTrue(Long userId);

    @Query("SELECT COUNT(l) FROM DailyWellnessLog l WHERE l.user.id = :userId AND l.waterTargetMl > 0 AND l.waterMl >= l.waterTargetMl")
    long countHydrationGoalDays(@Param("userId") Long userId);
}
