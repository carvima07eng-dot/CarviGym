package com.carvigym.api.wellness.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDate;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class DailyWellnessDTO {
    private LocalDate date;
    private Integer caloriesConsumed;
    private Integer caloriesTarget;
    private Integer proteinG;
    private Integer proteinTargetG;
    private Integer carbsG;
    private Integer carbsTargetG;
    private Integer fatG;
    private Integer fatTargetG;
    private Integer waterMl;
    private Integer waterTargetMl;
    private Double sleepHours;
    private Integer energyLevel;
    private Integer stressLevel;
    private Integer sorenessLevel;
    private Boolean wellbeingCheckInLogged;
    private Double bodyWeightKg;
    private Integer steps;
    private String notes;
    private Integer readinessScore;
    private String readinessLabel;
    private Integer wellnessXpEarnedToday;
}
