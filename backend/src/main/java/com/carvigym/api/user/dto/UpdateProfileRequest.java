package com.carvigym.api.user.dto;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class UpdateProfileRequest {

    @Size(max = 50, message = "El nombre no puede superar los 50 caracteres")
    private String displayName;

    @Size(max = 300, message = "La biografía no puede superar los 300 caracteres")
    private String bio;

    @Pattern(regexp = "STRENGTH|HYPERTROPHY|FAT_LOSS|ENDURANCE|GENERAL", message = "Objetivo no válido")
    private String fitnessGoal;

    @Pattern(regexp = "BEGINNER|INTERMEDIATE|ADVANCED", message = "Nivel no válido")
    private String experienceLevel;

    @Min(value = 1, message = "El objetivo semanal mínimo es 1 día")
    @Max(value = 7, message = "El objetivo semanal máximo es 7 días")
    private Integer weeklyGoal;

    private Boolean onboardingCompleted;
}
