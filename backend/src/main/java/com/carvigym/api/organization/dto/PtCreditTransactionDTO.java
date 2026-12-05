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
public class PtCreditTransactionDTO {
    private Long id;
    private Long packId;
    private String packName;
    private Long userId;
    private Integer deltaCredits;
    private Integer balanceAfter;
    private String transactionType;
    private String reason;
    private Long actorUserId;
    private String actorName;
    private LocalDateTime createdAt;

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class MyPtPacksResponse {
        private Long organizationId;
        private int totalRemainingCredits;
        private List<PtSessionPackDTO> packs;
        private List<PtCreditTransactionDTO> recentTransactions;
    }
}
