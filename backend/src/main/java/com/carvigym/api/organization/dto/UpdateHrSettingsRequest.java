package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.*;
import lombok.Data;

@Data
public class UpdateHrSettingsRequest {
    @DecimalMin("20.0")
    @DecimalMax("5000.0")
    private Double hrDailyAbsenteeismCostEur;

    @DecimalMin("1.0")
    @DecimalMax("60.0")
    private Double hrBaselineAbsenteeismDays;

    @Size(max = 400)
    private String defaultDepartments;

    private Boolean requireJoinApproval;

    @Size(max = 140)
    private String tagline;

    @Email
    @Size(max = 160)
    private String billingEmail;
}
