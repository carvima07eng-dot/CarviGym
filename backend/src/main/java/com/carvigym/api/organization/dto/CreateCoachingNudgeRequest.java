package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class CreateCoachingNudgeRequest {
    @Pattern(regexp = "^(CHECKIN|PRAISE|RETENTION|TECHNIQUE|GOAL_REVIEW)$",
            message = "Tipo de nudge inválido")
    private String nudgeType = "CHECKIN";

    @NotBlank
    @Size(min = 2, max = 500)
    private String message;
}
