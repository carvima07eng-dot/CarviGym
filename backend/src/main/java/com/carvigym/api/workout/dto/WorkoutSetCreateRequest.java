package com.carvigym.api.workout.dto;

import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.NotNull;
import lombok.Data;

@Data
public class WorkoutSetCreateRequest {

    @NotNull(message = "El ID del ejercicio es obligatorio")
    private Long exerciseId;

    @NotNull(message = "El peso es obligatorio")
    @Min(value = 0, message = "El peso no puede ser negativo")
    private Double weight;

    @NotNull(message = "Las repeticiones son obligatorias")
    @Min(value = 1, message = "Mínimo 1 repetición")
    private Integer reps;

    @Min(value = 1, message = "RPE mínimo 1")
    @Max(value = 10, message = "RPE máximo 10")
    private Integer rpe;
}
