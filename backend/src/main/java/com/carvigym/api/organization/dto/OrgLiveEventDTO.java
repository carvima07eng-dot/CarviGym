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
public class OrgLiveEventDTO {
    private Long organizationId;
    private String eventType;
    private String summary;
    private Long actorUserId;
    private Long targetId;
    private Long liveOccupancy;
    private Integer occupancyPercent;
    private LocalDateTime occurredAt;
}
