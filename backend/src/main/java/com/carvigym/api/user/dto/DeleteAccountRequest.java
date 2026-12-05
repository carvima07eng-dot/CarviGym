package com.carvigym.api.user.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class DeleteAccountRequest {

    @NotBlank(message = "Debes confirmar tu contraseña para eliminar la cuenta")
    @Size(max = 128, message = "La contraseña no puede superar los 128 caracteres")
    private String password;
}
