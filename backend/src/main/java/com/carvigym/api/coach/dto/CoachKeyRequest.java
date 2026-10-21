package com.carvigym.api.coach.dto;

import jakarta.validation.constraints.NotBlank;
import lombok.Data;

@Data
public class CoachKeyRequest {
    @NotBlank(message = "Pega tu API key")
    private String key;
}
