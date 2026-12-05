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

    @Pattern(regexp = "PUBLIC|FRIENDS_ONLY|PRIVATE", message = "Visibilidad de perfil no válida")
    private String profileVisibility;

    @Pattern(regexp = "EVERYONE|FRIENDS_ONLY|NONE", message = "Preferencia de mensajes directos no válida")
    private String allowDmsFrom;

    @Pattern(regexp = "ATHLETIC|LEAN|POWER|BALANCED", message = "Morfología de avatar no válida")
    private String avatarMorphology;

    @Min(value = 800, message = "El objetivo calórico mínimo es 800 kcal")
    @Max(value = 10000, message = "El objetivo calórico máximo es 10000 kcal")
    private Integer customCaloriesTarget;

    @Min(value = 30, message = "El objetivo mínimo de proteína es 30 g")
    @Max(value = 500, message = "El objetivo máximo de proteína es 500 g")
    private Integer customProteinTargetG;

    @Min(value = 0, message = "El objetivo mínimo de carbohidratos es 0 g")
    @Max(value = 1200, message = "El objetivo máximo de carbohidratos es 1200 g")
    private Integer customCarbsTargetG;

    @Min(value = 15, message = "El objetivo mínimo de grasas es 15 g")
    @Max(value = 350, message = "El objetivo máximo de grasas es 350 g")
    private Integer customFatTargetG;

    @Min(value = 500, message = "El objetivo mínimo de agua es 500 ml")
    @Max(value = 10000, message = "El objetivo máximo de agua es 10000 ml")
    private Integer customWaterTargetMl;

    @Pattern(regexp = "MALE|FEMALE|OTHER", message = "Sexo biológico no válido")
    private String biologicalSex;

    @Min(value = 1920, message = "Año de nacimiento no válido")
    @Max(value = 2020, message = "Año de nacimiento no válido")
    private Integer birthYear;

    @Pattern(regexp = "SEDENTARY|LIGHT|MODERATE|ACTIVE|VERY_ACTIVE", message = "Nivel de actividad no válido")
    private String activityLevel;
}
