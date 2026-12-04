package com.carvigym.api.organization.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;
import java.util.List;

/**
 * Corporate HR Wellbeing Analytics Dashboard with strict k>=5 complementary cell suppression.
 */
@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class HrDashboardDTO {
    private Long organizationId;
    private String organizationName;
    private int kAnonymityThreshold;
    private long totalEmployees;
    private long activeEmployees14d;
    private double activeParticipationPct;
    private long optedInEmployees;
    private double optInRatePct;
    private long optedInWithWellbeingLogs30d;
    private boolean orgWellbeingSuppressed;
    private String orgSuppressionReason;
    private Double avgSleepHours;
    private Double avgEnergyLevel;
    private Double avgStressLevel;
    private Double avgReadinessScore;
    private Double burnoutRiskPct;
    private long totalSteps30d;
    private double avgDailySteps;
    private List<DepartmentWellbeingDTO> departments;
    private HrRoiDTO roi;
    private LocalDateTime generatedAt;

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class DepartmentWellbeingDTO {
        private String department;
        private long totalMembers;
        private long activeMembers14d;
        private double participationPct;
        private long optedInCount;
        private long wellbeingSampleSize;
        private boolean suppressed;
        private String suppressionReason;
        private Double avgSleepHours;
        private Double avgEnergyLevel;
        private Double avgStressLevel;
        private Double avgReadinessScore;
        private Double burnoutRiskPct;
        private Long totalWorkouts30d;
        private Long totalSteps30d;
    }

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class HrRoiDTO {
        private long coveredEmployees;
        private double dailyAbsenteeismCostEur;
        private double baselineAbsenteeismDaysPerEmployee;
        private double estimatedAbsenteeismReductionPct;
        private double estimatedDaysSavedPerYear;
        private double estimatedAnnualSavingsEur;
        private double annualPlatformCostEur;
        private double netAnnualValueEur;
        private double roiMultiple;
        private String methodologyNote;
    }
}
