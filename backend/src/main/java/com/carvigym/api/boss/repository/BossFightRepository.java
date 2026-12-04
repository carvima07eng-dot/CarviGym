package com.carvigym.api.boss.repository;

import com.carvigym.api.boss.entity.BossFight;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

public interface BossFightRepository extends JpaRepository<BossFight, Long> {

    Optional<BossFight> findByWeekStart(LocalDate weekStart);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT b FROM BossFight b WHERE b.weekStart = :weekStart")
    Optional<BossFight> findByWeekStartForUpdate(@Param("weekStart") LocalDate weekStart);

    List<BossFight> findTop10ByOrderByWeekStartDesc();
}
