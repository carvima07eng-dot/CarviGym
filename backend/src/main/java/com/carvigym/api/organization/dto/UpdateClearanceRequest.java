package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class UpdateClearanceRequest {
    @NotBlank
    @Pattern(regexp = "^(CLEARED|MEDICAL_REVIEW_REQUIRED|RESTRICTED)$",
            message = "Estado de aptitud inválido (CLEARED, MEDICAL_REVIEW_REQUIRED o RESTRICTED)")
    private String clearanceStatus;

    @Size(max = 300)
    private String note;
}
