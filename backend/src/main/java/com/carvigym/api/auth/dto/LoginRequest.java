package com.carvigym.api.auth.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class LoginRequest {

    @NotBlank(message = "El nombre de usuario o email es obligatorio")
    @Size(max = 255, message = "El identificador no puede superar los 255 caracteres")
    private String username;

    @NotBlank(message = "La contraseña es obligatoria")
    @Size(max = 128, message = "La contraseña no puede superar los 128 caracteres")
    private String password;
}
