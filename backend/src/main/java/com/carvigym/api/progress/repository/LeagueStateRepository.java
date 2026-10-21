package com.carvigym.api.progress.repository;

import com.carvigym.api.progress.entity.LeagueState;
import org.springframework.data.jpa.repository.JpaRepository;

public interface LeagueStateRepository extends JpaRepository<LeagueState, Long> {
}
