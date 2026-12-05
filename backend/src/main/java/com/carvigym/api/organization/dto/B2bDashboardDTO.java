package com.carvigym.api.organization.dto;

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
public class B2bDashboardDTO {
    private OrganizationSummaryDTO organization;
    private long totalMembers;
    private long activeMembers;
    private long trialMembers;
    private long expiredMembers;
    private Double estimatedMrrEur;
    private Double mrrAtRiskEur;
    private Double recoverableExpiredMrrEur;
    private Double saasPlanMonthlyEur;
    private long liveOccupancy;
    private int occupancyPercent;
    private long checkInsToday;
    private long checkInsLast7Days;
    private double retentionRatePct;
    private double activeParticipationPct;
    private Integer avgVerifiedFormScore;
    private long atRiskCount;
    private long activeMemberSeats;
    private int maxMemberSeats;
    private long activeStaffSeats;
    private int maxStaffSeats;
    private long childSitesCount;
    private List<OrganizationMemberDTO> members;
    private List<OrganizationMemberDTO> atRiskMembers;
    private List<RecentCheckInDTO> recentCheckIns;
    private List<DepartmentStatDTO> departments;
    private List<PeakHourDTO> peakHours;

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class RecentCheckInDTO {
        private Long id;
        private Long userId;
        private String memberName;
        private String method;
        private LocalDateTime checkedInAt;
        private LocalDateTime checkedOutAt;
    }

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class DepartmentStatDTO {
        private String department;
        private long members;
        private long activeMembers;
        private long totalWorkouts30d;
        private double participationPct;
    }

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class PeakHourDTO {
        private int hour;
        private String label;
        private long checkIns;
    }
}
