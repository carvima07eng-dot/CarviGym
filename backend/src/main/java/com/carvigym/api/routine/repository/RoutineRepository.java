package com.carvigym.api.routine.repository;

import com.carvigym.api.routine.entity.Routine;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface RoutineRepository extends JpaRepository<Routine, Long> {
    Page<Routine> findByCreatorIdOrderByCreatedAtDesc(Long creatorId, Pageable pageable);

    @Query("SELECT r FROM Routine r WHERE r.isPublic = true AND " +
            "(LOWER(r.name) LIKE LOWER(CONCAT('%', :search, '%')) OR :search IS NULL) " +
            "ORDER BY r.timesImported DESC")
    Page<Routine> findPublicRoutines(@Param("search") String search, Pageable pageable);
}
