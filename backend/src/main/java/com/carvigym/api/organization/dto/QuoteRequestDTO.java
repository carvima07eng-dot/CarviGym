package com.carvigym.api.organization.dto;

import com.carvigym.api.organization.entity.OrganizationType;
import com.carvigym.api.organization.entity.SubscriptionTier;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class QuoteRequestDTO {
    private Long id;
    private Long organizationId;
    private OrganizationType orgType;
    private SubscriptionTier requestedTier;
    private String billingCycle;
    private Integer estimatedSeats;
    private Integer locationsCount;
    private String companyName;
    private String contactName;
    private String contactEmail;
    private Double estimatedMonthlyEur;
    private Double estimatedAnnualEur;
    private String notes;
    private String status;
    private LocalDateTime createdAt;
}
