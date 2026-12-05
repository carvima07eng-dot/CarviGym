package com.carvigym.api.coach.dto;

import jakarta.validation.constraints.*;
import lombok.Data;

import java.util.List;

@Data
public class SpotterChatRequest {
    @NotBlank
    @Size(max = 500)
    private String question;

    @Size(max = 120)
    private String exerciseName;

    @Size(max = 30)
    private String profile;

    @Min(0)
    @Max(500)
    private Integer reps;

    @Min(0)
    @Max(100)
    private Integer formScore;

    @DecimalMin("0.0")
    @DecimalMax("360.0")
    private Double primaryAngle;

    @DecimalMin("-180.0")
    @DecimalMax("360.0")
    private Double secondaryAngle;

    @DecimalMin("0.0")
    @DecimalMax("10.0")
    private Double currentVelocity;

    @DecimalMin("0.0")
    @DecimalMax("10.0")
    private Double avgVelocity;

    @DecimalMin("-100.0")
    @DecimalMax("100.0")
    private Double velocityLossPct;

    @Min(0)
    @Max(15)
    private Integer estimatedRir;

    @DecimalMin("0.0")
    @DecimalMax("360.0")
    private Double minAngleReached;

    @DecimalMin("0.0")
    @DecimalMax("600.0")
    private Double weight;

    @Size(max = 6)
    private List<@NotNull @Size(max = 180) String> exerciseCues;

    @Size(max = 10)
    private List<@NotNull @Size(max = 180) String> recentIssues;

    @Size(max = 8)
    private List<@NotNull @Size(max = 600) String> recentExchanges;
}
