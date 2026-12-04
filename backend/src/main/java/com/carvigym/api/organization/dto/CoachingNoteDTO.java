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
public class CoachingNoteDTO {
    private Long id;
    private Long organizationId;
    private Long clientUserId;
    private String clientName;
    private Long authorUserId;
    private String authorName;
    private String category;
    private String visibility;
    private String content;
    private boolean pinned;
    private Long relatedWorkoutId;
    private LocalDateTime createdAt;
    private LocalDateTime updatedAt;
}
