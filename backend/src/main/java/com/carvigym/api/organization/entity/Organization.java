package com.carvigym.api.organization.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDateTime;

@Entity
@Table(name = "organizations")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class Organization {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false, length = 120)
    private String name;

    @Column(nullable = false, unique = true, length = 80)
    private String slug;

    @Enumerated(EnumType.STRING)
    @Column(name = "org_type", nullable = false, length = 20)
    private OrganizationType orgType;

    @Column(name = "invite_code", nullable = false, unique = true, length = 24)
    private String inviteCode;

    @Column(length = 500)
    private String description;

    @Column(length = 80)
    private String city;

    @Column(length = 200)
    private String address;

    @Builder.Default
    @Column(name = "brand_color", nullable = false, length = 16)
    private String brandColor = "#7C5CFF";

    @Builder.Default
    @Column(name = "secondary_color", nullable = false, length = 16)
    private String secondaryColor = "#00D9FF";

    @Builder.Default
    @Enumerated(EnumType.STRING)
    @Column(name = "subscription_tier", nullable = false, length = 20)
    private SubscriptionTier subscriptionTier = SubscriptionTier.PRO;

    @Builder.Default
    @Column(name = "max_members", nullable = false)
    private Integer maxMembers = 500;

    @Builder.Default
    @Column(name = "max_capacity", nullable = false)
    private Integer maxCapacity = 80;

    @Builder.Default
    @Column(name = "monthly_fee_eur", nullable = false)
    private Double monthlyFeeEur = 49.0;

    @Builder.Default
    @Column(name = "is_public_directory", nullable = false)
    private Boolean isPublicDirectory = true;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "owner_id", nullable = false)
    private User owner;

    @Column(name = "created_at", nullable = false)
    private LocalDateTime createdAt;

    @Column(name = "updated_at", nullable = false)
    private LocalDateTime updatedAt;

    @Column(length = 140)
    private String tagline;

    @Builder.Default
    @Column(name = "is_demo", nullable = false)
    private Boolean isDemo = false;

    @Column(name = "logo_url", length = 500)
    private String logoUrl;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "parent_organization_id")
    private Organization parentOrganization;

    @Column(name = "site_label", length = 80)
    private String siteLabel;

    @Builder.Default
    @Column(name = "billing_cycle", nullable = false, length = 16)
    private String billingCycle = "MONTHLY";

    @Column(name = "trial_ends_at")
    private LocalDateTime trialEndsAt;

    @Enumerated(EnumType.STRING)
    @Column(name = "trial_tier", length = 20)
    private SubscriptionTier trialTier;

    @Column(name = "billing_email", length = 160)
    private String billingEmail;

    @Column(name = "default_departments", length = 400)
    private String defaultDepartments;

    @Builder.Default
    @Column(name = "hr_daily_absenteeism_cost_eur", nullable = false)
    private Double hrDailyAbsenteeismCostEur = 180.0;

    @Builder.Default
    @Column(name = "hr_baseline_absenteeism_days", nullable = false)
    private Double hrBaselineAbsenteeismDays = 9.5;

    @Builder.Default
    @Column(name = "require_join_approval", nullable = false)
    private Boolean requireJoinApproval = false;

    @Builder.Default
    @Column(name = "allow_self_check_in", nullable = false)
    private Boolean allowSelfCheckIn = true;

    @Builder.Default
    @Column(name = "require_waiver_for_access", nullable = false)
    private Boolean requireWaiverForAccess = false;

    @Builder.Default
    @Column(name = "late_cancel_hours", nullable = false)
    private Integer lateCancelHours = 0;

    @Version
    @Builder.Default
    @Column(nullable = false)
    private Long version = 0L;

    public SubscriptionTier effectiveSubscriptionTier() {
        SubscriptionTier base = subscriptionTier != null ? subscriptionTier : SubscriptionTier.STARTER;
        if (trialTier != null && trialEndsAt != null && trialEndsAt.isAfter(LocalDateTime.now())
                && trialTier.ordinal() > base.ordinal()) {
            return trialTier;
        }
        return base;
    }

    public boolean isTrialActive() {
        return trialTier != null && trialEndsAt != null && trialEndsAt.isAfter(LocalDateTime.now());
    }
}
