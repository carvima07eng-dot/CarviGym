package com.carvigym.api.workout.dto;

import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class WorkoutCreateRequest {
    @Size(max = 255, message = "Las notas no pueden superar los 255 caracteres")
    private String notes;
    private Boolean isLive;
    private Long routineId;
}
