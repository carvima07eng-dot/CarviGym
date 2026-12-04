package com.carvigym.api.wellness.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDate;
import java.time.LocalDateTime;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class BodyMeasurementDTO {
    private Long id;
    private LocalDate measuredOn;
    private Double weightKg;
    private Double bodyFatPct;
    private Double neckCm;
    private Double shouldersCm;
    private Double chestCm;
    private Double waistCm;
    private Double hipsCm;
    private Double leftBicepCm;
    private Double rightBicepCm;
    private Double leftThighCm;
    private Double rightThighCm;
    private Double leftCalfCm;
    private Double rightCalfCm;
    private String notes;
    private LocalDateTime createdAt;
}
