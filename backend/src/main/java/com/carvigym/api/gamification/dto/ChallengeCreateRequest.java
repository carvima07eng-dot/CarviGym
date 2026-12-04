package com.carvigym.api.gamification.dto;

import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.gamification.entity.ChallengeType;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class ChallengeCreateRequest {

    @NotBlank(message = "El título es obligatorio")
    @Size(max = 255, message = "El título no puede superar los 255 caracteres")
    private String title;

    @NotBlank(message = "La descripción es obligatoria")
    @Size(max = 500, message = "La descripción no puede superar los 500 caracteres")
    private String description;

    @NotNull(message = "El tipo es obligatorio")
    private ChallengeType type;

    private Long targetExerciseId;
    private MuscleGroup targetMuscleGroup;

    @NotBlank(message = "La métrica objetivo es obligatoria")
    private String targetMetric;
}
