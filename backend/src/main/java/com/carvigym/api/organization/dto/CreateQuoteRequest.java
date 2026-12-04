package com.carvigym.api.organization.dto;

import com.carvigym.api.organization.entity.OrganizationType;
import com.carvigym.api.organization.entity.SubscriptionTier;
import jakarta.validation.constraints.*;
import lombok.Data;

@Data
public class CreateQuoteRequest {
    private Long organizationId;

    @NotNull
    private OrganizationType orgType;

    @NotNull
    private SubscriptionTier requestedTier;

    @Pattern(regexp = "^(MONTHLY|ANNUAL)$", message = "Ciclo inválido (MONTHLY o ANNUAL)")
    private String billingCycle = "ANNUAL";

    @NotNull
    @Min(10)
    @Max(50000)
    private Integer estimatedSeats;

    @Min(1)
    @Max(500)
    private Integer locationsCount = 1;

    @NotBlank
    @Size(min = 2, max = 120)
    private String companyName;

    @NotBlank
    @Size(min = 2, max = 100)
    private String contactName;

    @NotBlank
    @Email
    @Size(max = 160)
    private String contactEmail;

    @Size(max = 800)
    private String notes;
}
