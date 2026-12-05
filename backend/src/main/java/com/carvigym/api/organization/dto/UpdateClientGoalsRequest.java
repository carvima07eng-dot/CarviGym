package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.*;
import lombok.Data;

import java.time.LocalDate;
import java.util.Set;

@Data
public class UpdateClientGoalsRequest {
    @Min(1)
    @Max(7)
    private Integer targetWorkoutsPerWeek;

    @DecimalMin("35.0")
    @DecimalMax("250.0")
    private Double targetWeightKg;

    @Min(1000)
    @Max(8000)
    private Integer targetCalories;

    @Min(40)
    @Max(400)
    private Integer targetProteinG;

    @Size(max = 240)
    private String bodyGoalSummary;

    private LocalDate goalTargetDate;

    /** Optional field names to explicitly clear (e.g. targetWeightKg, targetCalories, targetProteinG, targetWorkoutsPerWeek, bodyGoalSummary, goalTargetDate). */
    private Set<String> clearFields;
}
