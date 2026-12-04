package com.carvigym.api.organization.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.util.List;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class CoachingAnalyticsDTO {
    private Long organizationId;
    private long coachedMemberCount;
    private long uncoachedMemberCount;
    private double coachedRetentionPct;
    private double uncoachedRetentionPct;
    private double retentionLiftPct;
    private double coachedAvgWorkouts30d;
    private double uncoachedAvgWorkouts30d;
    private List<TrainerUtilizationDTO> trainers;

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class TrainerUtilizationDTO {
        private Long coachUserId;
        private String coachName;
        private String specialty;
        private long assignedClients;
        private int capacity;
        private double utilizationPct;
        private double avgClientWorkouts30d;
        private long atRiskClients;
        private long notesLast30d;
        private long nudgesLast30d;
    }
}
