package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class JoinOrganizationRequest {
    @NotBlank
    @Size(min = 3, max = 24)
    private String inviteCode;

    @Size(max = 80)
    private String department;
}
