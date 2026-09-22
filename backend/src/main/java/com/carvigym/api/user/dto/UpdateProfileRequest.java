package com.carvigym.api.user.dto;

import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class UpdateProfileRequest {

    @Size(max = 50, message = "El nombre no puede superar los 50 caracteres")
    private String displayName;

    @Size(max = 300, message = "La biografía no puede superar los 300 caracteres")
    private String bio;
}
