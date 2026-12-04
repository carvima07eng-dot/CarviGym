package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class OutreachRequest {
    @NotBlank
    @Size(min = 3, max = 500)
    private String message;
}
