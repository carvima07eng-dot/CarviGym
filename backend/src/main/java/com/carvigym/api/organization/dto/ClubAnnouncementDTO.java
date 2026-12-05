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
public class ClubAnnouncementDTO {
    private Long id;
    private String title;
    private String content;
    private String category;
    private boolean pinned;
    private String audienceScope;
    private String targetDepartment;
    private Long targetCoachUserId;
    private String priority;
    private LocalDateTime expiresAt;
    private String authorName;
    private LocalDateTime createdAt;
    private LocalDateTime updatedAt;
    private Boolean readByMe;
    private Long readCount;
    private Double readRatePct;
}
