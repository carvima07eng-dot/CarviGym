package com.carvigym.api.wellness.dto;

import jakarta.validation.constraints.*;
import lombok.Data;

@Data
public class TdeeCalculatorRequest {

    /** MALE, FEMALE, or OTHER */
    @NotBlank(message = "Indica sexo biológico (MALE, FEMALE u OTHER)")
    @Size(max = 16)
    private String biologicalSex;

    /** Age in years (optional if birthYear is provided) */
    @Min(14)
    @Max(100)
    private Integer age;

    /** Birth year (optional if age is provided) */
    @Min(1920)
    @Max(2015)
    private Integer birthYear;

    @NotNull
    @DecimalMin("120.0")
    @DecimalMax("240.0")
    private Double heightCm;

    @NotNull
    @DecimalMin("35.0")
    @DecimalMax("250.0")
    private Double weightKg;

    /** SEDENTARY, LIGHT, MODERATE, ACTIVE, VERY_ACTIVE */
    @NotBlank(message = "Indica nivel de actividad")
    @Size(max = 24)
    private String activityLevel;

    /** Optional override: STRENGTH, HYPERTROPHY, FAT_LOSS, ENDURANCE, GENERAL */
    @Size(max = 20)
    private String goal;

    private Boolean applyToProfile = false;
}
