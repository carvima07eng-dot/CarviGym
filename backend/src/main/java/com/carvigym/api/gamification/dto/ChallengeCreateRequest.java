package com.carvigym.api.gamification.dto;

import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.gamification.entity.ChallengeType;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import lombok.Data;

@Data
public class ChallengeCreateRequest {

    @NotBlank(message = "El título es obligatorio")
    private String title;

    @NotBlank(message = "La descripción es obligatoria")
    private String description;

    @NotNull(message = "El tipo es obligatorio")
    private ChallengeType type;

    private Long targetExerciseId;
    private MuscleGroup targetMuscleGroup;

    @NotBlank(message = "La métrica objetivo es obligatoria")
    private String targetMetric;
}
