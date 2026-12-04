package com.carvigym.api.organization.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDateTime;

@Entity
@Table(name = "organization_quote_requests")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class OrganizationQuoteRequest {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "organization_id")
    private Organization organization;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "requested_by_user_id", nullable = false)
    private User requestedBy;

    @Enumerated(EnumType.STRING)
    @Column(name = "org_type", nullable = false, length = 20)
    private OrganizationType orgType;

    @Enumerated(EnumType.STRING)
    @Column(name = "requested_tier", nullable = false, length = 20)
    private SubscriptionTier requestedTier;

    @Builder.Default
    @Column(name = "billing_cycle", nullable = false, length = 16)
    private String billingCycle = "ANNUAL";

    @Column(name = "estimated_seats", nullable = false)
    private Integer estimatedSeats;

    @Builder.Default
    @Column(name = "locations_count", nullable = false)
    private Integer locationsCount = 1;

    @Column(name = "company_name", nullable = false, length = 120)
    private String companyName;

    @Column(name = "contact_name", nullable = false, length = 100)
    private String contactName;

    @Column(name = "contact_email", nullable = false, length = 160)
    private String contactEmail;

    @Column(name = "estimated_monthly_eur", nullable = false)
    private Double estimatedMonthlyEur;

    @Column(name = "estimated_annual_eur", nullable = false)
    private Double estimatedAnnualEur;

    @Column(length = 800)
    private String notes;

    @Builder.Default
    @Column(nullable = false, length = 24)
    private String status = "NEW";

    @Column(name = "created_at", nullable = false)
    private LocalDateTime createdAt;
}
