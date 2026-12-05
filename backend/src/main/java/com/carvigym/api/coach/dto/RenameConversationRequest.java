package com.carvigym.api.coach.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class RenameConversationRequest {
    @NotBlank(message = "El título no puede estar vacío")
    @Size(max = 80, message = "El título no puede superar los 80 caracteres")
    private String title;
}
