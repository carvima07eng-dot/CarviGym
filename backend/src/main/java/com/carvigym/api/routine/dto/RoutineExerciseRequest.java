package com.carvigym.api.routine.dto;

import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class RoutineExerciseRequest {
    @NotNull(message = "El ejercicio es obligatorio")
    private Long exerciseId;

    @NotNull(message = "Las series objetivo son obligatorias")
    @Min(value = 1, message = "Mínimo 1 serie")
    @Max(value = 50, message = "Máximo 50 series")
    private Integer targetSets;

    @NotBlank(message = "Las repeticiones objetivo son obligatorias")
    @Size(max = 50, message = "Las repeticiones no pueden superar los 50 caracteres")
    private String targetReps;

    @DecimalMin(value = "0.0", message = "El peso objetivo no puede ser negativo")
    @DecimalMax(value = "2000.0", message = "El peso máximo permitido es 2000 kg")
    private Double targetWeight;

    @Min(value = 0, message = "El descanso no puede ser negativo")
    @Max(value = 3600, message = "El descanso máximo es 3600 segundos")
    private Integer restSeconds;

    @Size(max = 8, message = "El grupo de superserie no puede superar los 8 caracteres")
    private String supersetGroup;

    @Size(max = 255, message = "Las notas no pueden superar los 255 caracteres")
    private String notes;
}
