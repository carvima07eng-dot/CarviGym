package com.carvigym.api.wellness.dto;

import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.Size;
import lombok.Data;

import java.time.LocalDate;

@Data
public class UpdateWellnessRequest {
    private LocalDate date;

    @Min(0)
    @Max(12000)
    private Integer waterMl;

    @Min(-5000)
    @Max(5000)
    private Integer addWaterMl;

    @Min(1000)
    @Max(8000)
    private Integer waterTargetMl;

    @Min(1000)
    @Max(8000)
    private Integer caloriesTarget;

    @Min(40)
    @Max(400)
    private Integer proteinTargetG;

    @Min(30)
    @Max(900)
    private Integer carbsTargetG;

    @Min(20)
    @Max(250)
    private Integer fatTargetG;

    @DecimalMin("0.0")
    @DecimalMax("24.0")
    private Double sleepHours;

    @Min(1)
    @Max(5)
    private Integer energyLevel;

    @Min(1)
    @Max(5)
    private Integer stressLevel;

    @Min(1)
    @Max(5)
    private Integer sorenessLevel;

    @DecimalMin("30.0")
    @DecimalMax("250.0")
    private Double bodyWeightKg;

    @Min(0)
    @Max(100000)
    private Integer steps;

    @Size(max = 400)
    private String notes;
}
