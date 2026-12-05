package com.carvigym.api.coach.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class CoachKeyRequest {
    @NotBlank(message = "Pega tu API key")
    @Size(max = 200, message = "La API key no puede superar los 200 caracteres")
    private String key;
}
