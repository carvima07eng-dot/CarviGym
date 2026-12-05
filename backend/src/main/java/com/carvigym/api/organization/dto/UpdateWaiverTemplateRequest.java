package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class UpdateWaiverTemplateRequest {
    @NotBlank
    @Size(min = 3, max = 140)
    private String title;

    @NotBlank
    @Size(min = 20, max = 8000)
    private String legalBody;

    private Boolean requireParq = true;

    private Boolean requireEmergencyContact = true;

    private Boolean requireWaiverForAccess;
}
