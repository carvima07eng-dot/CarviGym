package com.carvigym.api.organization.dto;

import com.carvigym.api.organization.entity.MembershipStatus;
import com.carvigym.api.organization.entity.OrganizationRole;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDate;
import java.time.LocalDateTime;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class OrganizationMemberDTO {
    private Long userId;
    private String username;
    private String displayName;
    private String profileImageUrl;
    private OrganizationRole role;
    private MembershipStatus membershipStatus;
    private String planName;
    private Double monthlyPriceEur;
    private String department;
    private LocalDate renewalDate;
    private LocalDateTime joinedAt;
    private LocalDateTime lastActivityAt;
    private LocalDateTime lastOutreachAt;
    private LocalDateTime lastCoachCheckinAt;
    private long sessionsLast30Days;
    private long checkInsLast30Days;
    private Integer avgFormScore;
    private Integer currentStreak;
    private Integer daysInactive;
    private Integer churnRiskScore;
    private String churnRiskLevel;
    private String churnReason;
    private Long assignedCoachUserId;
    private String assignedCoachName;
    private String coachSpecialty;
    private Integer coachingCapacity;
    private Integer targetWorkoutsPerWeek;
    private Boolean shareWellnessAggregate;
    private Boolean shareWellnessWithCoach;
    private Boolean currentlyInside;
    private LocalDateTime checkedInSince;
    private String parqClearanceStatus;
    private Integer ptCreditsRemaining;
}
