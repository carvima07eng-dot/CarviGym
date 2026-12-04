package com.carvigym.api.wellness.repository;

import com.carvigym.api.wellness.entity.BodyMeasurement;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

public interface BodyMeasurementRepository extends JpaRepository<BodyMeasurement, Long> {

    Optional<BodyMeasurement> findByUserIdAndMeasuredOn(Long userId, LocalDate measuredOn);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT m FROM BodyMeasurement m WHERE m.user.id = :userId AND m.measuredOn = :measuredOn")
    Optional<BodyMeasurement> findByUserIdAndMeasuredOnForUpdate(@Param("userId") Long userId,
                                                                 @Param("measuredOn") LocalDate measuredOn);

    Optional<BodyMeasurement> findByIdAndUserId(Long id, Long userId);

    List<BodyMeasurement> findTop30ByUserIdOrderByMeasuredOnDesc(Long userId);

    Optional<BodyMeasurement> findFirstByUserIdOrderByMeasuredOnAsc(Long userId);

    Optional<BodyMeasurement> findFirstByUserIdAndWeightKgIsNotNullOrderByMeasuredOnDesc(Long userId);
}
