package com.carvigym.api.organization.dto;

import com.carvigym.api.organization.entity.MembershipStatus;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class CheckInResultDTO {
    private boolean accessGranted;
    private String action;
    private boolean alreadyCheckedIn;
    private String message;
    private Long memberUserId;
    private String memberName;
    private String planName;
    private MembershipStatus membershipStatus;
    private String method;
    private LocalDateTime checkedInAt;
    private long currentOccupancy;
    private int maxCapacity;
    private int occupancyPercent;
    private boolean capacityWarning;
    private Integer currentStreak;
    private String churnRiskLevel;
    private String churnAlert;
    private Boolean waiverRequired;
    private String parqClearanceStatus;
}
