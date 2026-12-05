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
public class RetentionSummaryDTO {
    private Long organizationId;
    private double recoveredMrr30dEur;
    private long membersRescued30d;
    private long totalInterventions30d;
    private long openInterventions;
    private double rescueConversionPct;
    private List<RetentionPlaybookDTO> playbooks;
    private List<RetentionInterventionDTO> recentInterventions;

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class BatchOutreachResultDTO {
        private int sentCount;
        private int skippedCooldownCount;
        private int skippedIneligibleCount;
        private List<RetentionInterventionDTO> interventions;
    }
}
