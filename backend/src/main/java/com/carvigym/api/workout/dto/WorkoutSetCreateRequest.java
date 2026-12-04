package com.carvigym.api.workout.dto;

import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class WorkoutSetCreateRequest {

    @NotNull(message = "El ID del ejercicio es obligatorio")
    private Long exerciseId;

    @NotNull(message = "El peso es obligatorio")
    @DecimalMin(value = "0.0", message = "El peso no puede ser negativo")
    @DecimalMax(value = "600.0", message = "El peso máximo permitido es 600 kg")
    private Double weight;

    @NotNull(message = "Las repeticiones son obligatorias")
    @Min(value = 1, message = "Mínimo 1 repetición")
    @Max(value = 200, message = "Máximo 200 repeticiones")
    private Integer reps;

    @Min(value = 1, message = "RPE mínimo 1")
    @Max(value = 10, message = "RPE máximo 10")
    private Integer rpe;

    @Min(value = 0, message = "Puntuación técnica mínima 0")
    @Max(value = 100, message = "Puntuación técnica máxima 100")
    private Integer formScore;

    @DecimalMin(value = "0.0", message = "La velocidad media no puede ser negativa")
    @DecimalMax(value = "10.0", message = "Velocidad media fuera de rango")
    private Double avgVelocity;

    @Size(max = 500, message = "El feedback técnico no puede superar 500 caracteres")
    private String formFeedback;
}
