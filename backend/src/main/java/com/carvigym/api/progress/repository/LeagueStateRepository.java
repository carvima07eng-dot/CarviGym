package com.carvigym.api.progress.repository;

import com.carvigym.api.progress.entity.LeagueState;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.Optional;

public interface LeagueStateRepository extends JpaRepository<LeagueState, Long> {

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT ls FROM LeagueState ls WHERE ls.id = :id")
    Optional<LeagueState> findByIdForUpdate(@Param("id") Long id);
}
