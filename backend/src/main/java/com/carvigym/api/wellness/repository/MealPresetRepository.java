package com.carvigym.api.wellness.repository;

import com.carvigym.api.wellness.entity.MealPreset;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface MealPresetRepository extends JpaRepository<MealPreset, Long> {

    @Query("SELECT p FROM MealPreset p LEFT JOIN p.user u WHERE u.id = :userId OR u IS NULL " +
            "ORDER BY CASE WHEN u IS NULL THEN 1 ELSE 0 END ASC, p.useCount DESC, p.createdAt DESC")
    List<MealPreset> findAvailableForUser(@Param("userId") Long userId);

    List<MealPreset> findByUserIsNull();

    long countByUserId(Long userId);

    Optional<MealPreset> findByIdAndUserId(Long id, Long userId);

    @Query("SELECT p FROM MealPreset p LEFT JOIN p.user u WHERE p.id = :id AND (u.id = :userId OR u IS NULL)")
    Optional<MealPreset> findAvailableByIdForUser(@Param("id") Long id, @Param("userId") Long userId);

    @Modifying(flushAutomatically = true)
    @Query("UPDATE MealPreset p SET p.useCount = p.useCount + 1 WHERE p.id = :id")
    void incrementUseCount(@Param("id") Long id);
}
