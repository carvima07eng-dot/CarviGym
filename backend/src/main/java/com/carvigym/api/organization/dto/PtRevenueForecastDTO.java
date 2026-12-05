package com.carvigym.api.organization.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDate;
import java.util.List;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class PtRevenueForecastDTO {
    private Long organizationId;
    private long activePacksCount;
    private long totalRemainingCredits;
    private long sessionsConsumed30d;
    private double deferredRevenueEur;
    private double recognizedRevenue30dEur;
    private double avgRevenuePerSessionEur;
    private List<LowBalanceUpsellDTO> lowBalanceUpsellCandidates;

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class LowBalanceUpsellDTO {
        private Long packId;
        private Long userId;
        private String memberName;
        private String packName;
        private Integer remainingCredits;
        private Integer totalCredits;
        private LocalDate expiresAt;
        private String coachName;
    }
}
