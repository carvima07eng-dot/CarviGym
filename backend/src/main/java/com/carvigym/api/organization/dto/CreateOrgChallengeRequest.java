package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.*;
import lombok.Data;

import java.time.LocalDate;

@Data
public class CreateOrgChallengeRequest {
    @NotBlank
    @Size(min = 3, max = 140)
    private String title;

    @NotBlank
    @Size(min = 3, max = 500)
    private String description;

    @NotBlank
    @Pattern(regexp = "^(total_steps|wellness_checkins|club_checkins|total_workouts|total_volume)$",
            message = "Métrica inválida")
    private String targetMetric;

    @Pattern(regexp = "^(INDIVIDUAL|DEPARTMENT)$", message = "Modo de equipo inválido")
    private String teamMode = "INDIVIDUAL";

    private LocalDate startDate;
    private LocalDate endDate;

    @DecimalMin("1.0")
    @DecimalMax("10000000.0")
    private Double targetValue;

    @Min(0)
    @Max(2000)
    private Integer rewardXp = 150;

    private Boolean autoEnrollActiveMembers = true;
}
