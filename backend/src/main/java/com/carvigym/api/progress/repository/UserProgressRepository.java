package com.carvigym.api.progress.repository;

import com.carvigym.api.progress.entity.League;
import com.carvigym.api.progress.entity.UserProgress;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

public interface UserProgressRepository extends JpaRepository<UserProgress, Long> {

    Optional<UserProgress> findByUserId(Long userId);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT p FROM UserProgress p WHERE p.user.id = :userId")
    Optional<UserProgress> findByUserIdForUpdate(@Param("userId") Long userId);

    @Query("SELECT p FROM UserProgress p JOIN FETCH p.user WHERE p.league = :league AND p.user.isDemo = false")
    List<UserProgress> findByLeagueWithUser(@Param("league") League league);

    @Query("SELECT u.id FROM User u WHERE u.isDemo = false AND NOT EXISTS (SELECT p FROM UserProgress p WHERE p.user = u)")
    List<Long> findUserIdsWithoutProgress();

    /**
     * Updates ONLY league transition columns during weekly close, never touching totalXp
     * so concurrent XP awards can never suffer a lost update.
     */
    @Modifying(flushAutomatically = true, clearAutomatically = false)
    @Query("UPDATE UserProgress p SET p.league = :league, p.lastResult = :lastResult, " +
            "p.lastResultFrom = :lastResultFrom, p.lastResultPosition = :lastResultPosition, " +
            "p.lastResultWeek = :lastResultWeek, p.version = p.version + 1 WHERE p.id = :id")
    int updateWeeklyLeagueResult(@Param("id") Long id,
                                 @Param("league") League league,
                                 @Param("lastResult") String lastResult,
                                 @Param("lastResultFrom") League lastResultFrom,
                                 @Param("lastResultPosition") Integer lastResultPosition,
                                 @Param("lastResultWeek") LocalDate lastResultWeek);
}
