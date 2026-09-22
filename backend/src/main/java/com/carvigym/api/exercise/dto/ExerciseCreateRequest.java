package com.carvigym.api.exercise.dto;

import com.carvigym.api.exercise.entity.ExerciseCategory;
import com.carvigym.api.exercise.entity.MuscleGroup;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import lombok.Data;

@Data
public class ExerciseCreateRequest {

    @NotBlank(message = "El nombre del ejercicio es obligatorio")
    private String name;

    @NotNull(message = "El grupo muscular es obligatorio")
    private MuscleGroup muscleGroup;

    @NotNull(message = "La categoría es obligatoria")
    private ExerciseCategory category;

    private String description;
}
