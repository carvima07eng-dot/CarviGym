package com.carvigym.api.auth.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class RefreshRequest {

    @NotBlank(message = "El refresh token es obligatorio")
    @Size(max = 2048, message = "El refresh token no es válido")
    private String refreshToken;
}
