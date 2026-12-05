package com.carvigym.api.organization.dto;

import com.carvigym.api.organization.entity.SubscriptionTier;
import jakarta.validation.constraints.*;
import lombok.Data;

@Data
public class UpdateSubscriptionRequest {
    private SubscriptionTier subscriptionTier;

    @Pattern(regexp = "^(MONTHLY|ANNUAL)$", message = "Ciclo de facturación inválido (MONTHLY o ANNUAL)")
    private String billingCycle;

    @Email
    @Size(max = 160)
    private String billingEmail;

    @Size(max = 140)
    private String tagline;

    @Pattern(regexp = "^#[0-9A-Fa-f]{6}$", message = "Color hexadecimal inválido")
    private String brandColor;

    @Pattern(regexp = "^#[0-9A-Fa-f]{6}$", message = "Color hexadecimal inválido")
    private String secondaryColor;

    @Min(5)
    @Max(2000)
    private Integer maxCapacity;

    @DecimalMin("0.0")
    @DecimalMax("5000.0")
    private Double monthlyFeeEur;

    @Size(max = 500)
    private String description;

    @Size(max = 400)
    private String defaultDepartments;

    private Boolean isPublicDirectory;

    private Boolean requireJoinApproval;

    private Boolean allowSelfCheckIn;

    private Boolean requireWaiverForAccess;

    @Min(0)
    @Max(72)
    private Integer lateCancelHours;
}
