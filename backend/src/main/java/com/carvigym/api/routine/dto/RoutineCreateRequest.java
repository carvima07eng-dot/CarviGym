package com.carvigym.api.routine.dto;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotEmpty;
import jakarta.validation.constraints.Size;
import lombok.Data;

import java.util.List;

@Data
public class RoutineCreateRequest {
    @NotBlank(message = "El nombre es obligatorio")
    @Size(max = 255, message = "El nombre no puede superar los 255 caracteres")
    private String name;

    @Size(max = 500, message = "La descripción no puede superar los 500 caracteres")
    private String description;

    private Boolean isPublic;

    @Valid
    @NotEmpty(message = "La rutina debe tener al menos un ejercicio")
    @Size(min = 1, max = 40, message = "La rutina debe tener entre 1 y 40 ejercicios")
    private List<RoutineExerciseRequest> exercises;
}
