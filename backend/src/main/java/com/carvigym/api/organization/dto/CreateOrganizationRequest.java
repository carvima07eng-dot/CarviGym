package com.carvigym.api.organization.dto;

import com.carvigym.api.organization.entity.OrganizationType;
import com.carvigym.api.organization.entity.SubscriptionTier;
import jakarta.validation.constraints.*;
import lombok.Data;

@Data
public class CreateOrganizationRequest {
    @NotBlank
    @Size(min = 2, max = 120)
    private String name;

    @NotNull
    private OrganizationType orgType;

    @Size(max = 140)
    private String tagline;

    @Size(max = 500)
    private String description;

    @Size(max = 80)
    private String city;

    @Size(max = 200)
    private String address;

    @Size(max = 80)
    private String siteLabel;

    @Pattern(regexp = "^#[0-9A-Fa-f]{6}$", message = "Color hexadecimal inválido")
    private String brandColor;

    @Pattern(regexp = "^#[0-9A-Fa-f]{6}$", message = "Color hexadecimal inválido")
    private String secondaryColor;

    private SubscriptionTier subscriptionTier;

    @Pattern(regexp = "^(MONTHLY|ANNUAL)$", message = "Ciclo de facturación inválido (MONTHLY o ANNUAL)")
    private String billingCycle;

    @Email
    @Size(max = 160)
    private String billingEmail;

    @Size(max = 400)
    private String defaultDepartments;

    @Min(5)
    @Max(2000)
    private Integer maxCapacity;

    @DecimalMin("0.0")
    @DecimalMax("5000.0")
    private Double monthlyFeeEur;

    private Boolean isPublicDirectory;

    private Boolean requireJoinApproval;

    /** Opt-in starter class seeding for quick onboarding (defaults to false for clean production gyms). */
    private Boolean seedStarterContent;
}
