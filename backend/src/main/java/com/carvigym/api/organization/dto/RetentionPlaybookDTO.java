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
public class RetentionPlaybookDTO {
    private Long id;
    private Long organizationId;
    private String name;
    private String triggerType;
    private Integer inactivityDays;
    private String channel;
    private String messageTemplate;
    private boolean active;
    private LocalDateTime updatedAt;
}
