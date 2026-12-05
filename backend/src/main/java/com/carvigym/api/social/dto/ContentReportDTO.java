package com.carvigym.api.social.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class ContentReportDTO {
    private Long id;
    private String targetType;
    private Long targetId;
    private String reason;
    private String details;
    private String status;
    private LocalDateTime createdAt;
}
