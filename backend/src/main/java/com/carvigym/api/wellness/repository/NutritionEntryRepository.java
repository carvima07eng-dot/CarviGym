package com.carvigym.api.wellness.repository;

import com.carvigym.api.wellness.entity.NutritionEntry;
import org.springframework.data.jpa.repository.JpaRepository;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

public interface NutritionEntryRepository extends JpaRepository<NutritionEntry, Long> {
    List<NutritionEntry> findByUserIdAndLogDateOrderByCreatedAtAsc(Long userId, LocalDate logDate);

    Optional<NutritionEntry> findByIdAndUserId(Long id, Long userId);
}
