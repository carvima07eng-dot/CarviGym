package com.carvigym.api.coach.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class CoachRoutineRequest {
    /** What the routine is for, in the user's words, e.g. "pierna en 45 minutos". */
    @NotBlank(message = "Describe la rutina que quieres")
    @Size(max = 300, message = "La descripción es demasiado larga")
    private String goal;
}
