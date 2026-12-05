package com.carvigym.api.organization.dto;

import com.carvigym.api.organization.entity.MembershipStatus;
import com.carvigym.api.organization.entity.OrganizationRole;
import com.carvigym.api.organization.entity.OrganizationType;
import com.carvigym.api.organization.entity.SubscriptionTier;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;
import java.util.List;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class OrganizationSummaryDTO {
    private Long id;
    private String name;
    private String slug;
    private OrganizationType orgType;
    private String inviteCode;
    private String tagline;
    private String description;
    private String city;
    private String address;
    private String logoUrl;
    private String brandColor;
    private String secondaryColor;
    private SubscriptionTier subscriptionTier;
    private SubscriptionTier effectiveSubscriptionTier;
    private String billingCycle;
    private String billingEmail;
    private SubscriptionTier trialTier;
    private LocalDateTime trialEndsAt;
    private Boolean isDemo;
    private Long parentOrganizationId;
    private String siteLabel;
    private String defaultDepartments;
    private Boolean isPublicDirectory;
    private Boolean requireJoinApproval;
    private Boolean allowSelfCheckIn;
    private Boolean requireWaiverForAccess;
    private Integer lateCancelHours;
    private Integer maxMembers;
    private Integer maxStaffSeats;
    private Integer maxCapacity;
    private Double monthlyFeeEur;
    private long memberCount;
    private long currentOccupancy;
    private OrganizationRole myRole;
    private MembershipStatus myMembershipStatus;
    private String myPlanName;
    private String myDepartment;
    private Boolean myShareWellnessAggregate;
    private Boolean myShareWellnessWithCoach;
    private String myParqClearanceStatus;
    private Integer myPtCreditsRemaining;
    private String myPassToken;
    private String myQrPayload;
    private List<String> includedFeatures;
}
