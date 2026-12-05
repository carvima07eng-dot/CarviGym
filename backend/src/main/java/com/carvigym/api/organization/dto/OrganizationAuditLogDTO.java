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
public class OrganizationAuditLogDTO {
    private Long id;
    private Long organizationId;
    private Long actorUserId;
    private String actorName;
    private String actorUsername;
    private String action;
    private String targetType;
    private Long targetId;
    private String summary;
    private String metadataJson;
    private String ipAddress;
    private LocalDateTime createdAt;
}
