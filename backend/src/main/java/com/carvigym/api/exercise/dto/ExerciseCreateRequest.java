package com.carvigym.api.exercise.dto;

import com.carvigym.api.exercise.entity.Difficulty;
import com.carvigym.api.exercise.entity.Equipment;
import com.carvigym.api.exercise.entity.ExerciseCategory;
import com.carvigym.api.exercise.entity.MovementPattern;
import com.carvigym.api.exercise.entity.MuscleGroup;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class ExerciseCreateRequest {

    @NotBlank(message = "El nombre del ejercicio es obligatorio")
    @Size(max = 255, message = "El nombre no puede superar los 255 caracteres")
    private String name;

    @NotNull(message = "El grupo muscular es obligatorio")
    private MuscleGroup muscleGroup;

    @NotNull(message = "La categoría es obligatoria")
    private ExerciseCategory category;

    @Size(max = 255, message = "La descripción no puede superar los 255 caracteres")
    private String description;

    private Equipment equipment;

    private Difficulty difficulty;

    private MovementPattern movementPattern;

    @Min(value = 15, message = "El descanso por defecto mínimo es 15 segundos")
    @Max(value = 600, message = "El descanso por defecto máximo es 600 segundos")
    private Integer defaultRestSeconds;
}
