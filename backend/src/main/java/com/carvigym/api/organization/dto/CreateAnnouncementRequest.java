package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import lombok.Data;

import java.time.LocalDateTime;

@Data
public class CreateAnnouncementRequest {
    @NotBlank
    @Size(min = 2, max = 120)
    private String title;

    @NotBlank
    @Size(min = 2, max = 600)
    private String content;

    @Size(max = 24)
    private String category = "GENERAL";

    private Boolean pinned = false;

    @Pattern(regexp = "^(ALL|DEPARTMENT|COACH_CLIENTS|AT_RISK)$",
            message = "Audiencia inválida (ALL, DEPARTMENT, COACH_CLIENTS o AT_RISK)")
    private String audienceScope = "ALL";

    @Size(max = 80)
    private String targetDepartment;

    private Long targetCoachUserId;

    @Pattern(regexp = "^(NORMAL|IMPORTANT|URGENT)$",
            message = "Prioridad inválida (NORMAL, IMPORTANT o URGENT)")
    private String priority = "NORMAL";

    private LocalDateTime expiresAt;
}
