package com.carvigym.api.friends.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class ReminderCreateRequest {
    @NotNull(message = "El ID del amigo es obligatorio")
    private Long receiverId;
    @NotBlank(message = "El mensaje es obligatorio")
    @Size(max = 200, message = "Máximo 200 caracteres")
    private String message;
}
