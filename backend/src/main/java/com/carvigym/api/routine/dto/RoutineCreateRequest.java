package com.carvigym.api.routine.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotEmpty;
import lombok.Data;

import java.util.List;

@Data
public class RoutineCreateRequest {
    @NotBlank(message = "El nombre es obligatorio")
    private String name;
    private String description;
    private Boolean isPublic;
    @NotEmpty(message = "La rutina debe tener al menos un ejercicio")
    private List<RoutineExerciseRequest> exercises;
}
