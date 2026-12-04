package com.carvigym.api.gamification.repository;

import com.carvigym.api.gamification.entity.Streak;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDate;
import java.util.Collection;
import java.util.List;
import java.util.Optional;

public interface StreakRepository extends JpaRepository<Streak, Long> {

    Optional<Streak> findByUserId(Long userId);

    @Query("SELECT s FROM Streak s JOIN FETCH s.user WHERE s.user.id IN :userIds")
    List<Streak> findByUserIdIn(@Param("userIds") Collection<Long> userIds);

    @Query("SELECT s FROM Streak s JOIN FETCH s.user WHERE s.lastWorkoutDate < :yesterday AND s.currentStreak > 0")
    List<Streak> findBrokenStreaks(@Param("yesterday") LocalDate yesterday);
}
