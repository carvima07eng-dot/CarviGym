package com.carvigym.api.organization.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class CoachingNudgeDTO {
    private Long id;
    private Long organizationId;
    private Long clientUserId;
    private Long senderUserId;
    private String senderName;
    private String nudgeType;
    private String message;
    private Long chatMessageId;
    private LocalDateTime createdAt;
}
