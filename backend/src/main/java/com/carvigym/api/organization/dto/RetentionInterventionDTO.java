package com.carvigym.api.organization.dto;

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
public class RetentionInterventionDTO {
    private Long id;
    private Long organizationId;
    private Long userId;
    private String memberName;
    private Long assignedStaffUserId;
    private String assignedStaffName;
    private Double riskScore;
    private String status;
    private String offerCode;
    private String offerType;
    private String offerLabel;
    private LocalDate offerExpiresAt;
    private String message;
    private Long chatMessageId;
    private LocalDateTime triggeredAt;
    private LocalDateTime resolvedAt;
}
