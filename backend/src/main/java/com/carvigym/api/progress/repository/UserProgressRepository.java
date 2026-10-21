package com.carvigym.api.progress.repository;

import com.carvigym.api.progress.entity.League;
import com.carvigym.api.progress.entity.UserProgress;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;

import java.util.List;
import java.util.Optional;

public interface UserProgressRepository extends JpaRepository<UserProgress, Long> {

    Optional<UserProgress> findByUserId(Long userId);

    @Query("SELECT p FROM UserProgress p JOIN FETCH p.user WHERE p.league = :league")
    List<UserProgress> findByLeagueWithUser(League league);

    @Query("SELECT u.id FROM User u WHERE NOT EXISTS (SELECT p FROM UserProgress p WHERE p.user = u)")
    List<Long> findUserIdsWithoutProgress();
}
