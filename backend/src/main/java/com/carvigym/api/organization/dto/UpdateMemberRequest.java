package com.carvigym.api.organization.dto;

import com.carvigym.api.organization.entity.MembershipStatus;
import com.carvigym.api.organization.entity.OrganizationRole;
import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Size;
import lombok.Data;

import java.time.LocalDate;

@Data
public class UpdateMemberRequest {
    private OrganizationRole role;
    private MembershipStatus membershipStatus;

    @Size(max = 60)
    private String planName;

    @DecimalMin("0.0")
    @DecimalMax("5000.0")
    private Double monthlyPriceEur;

    @Size(max = 80)
    private String department;

    private LocalDate renewalDate;
}
