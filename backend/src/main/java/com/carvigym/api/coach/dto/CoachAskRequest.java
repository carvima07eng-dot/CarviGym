package com.carvigym.api.coach.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class CoachAskRequest {
    @NotBlank(message = "Escribe una pregunta")
    @Size(max = 1000, message = "La pregunta es demasiado larga")
    private String content;

    /** The saved chat to continue; empty starts a new one. */
    private Long conversationId;
}
