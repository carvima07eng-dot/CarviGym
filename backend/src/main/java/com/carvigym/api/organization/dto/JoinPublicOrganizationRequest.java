package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class JoinPublicOrganizationRequest {
    @Size(max = 80)
    private String department;
}
