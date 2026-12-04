package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.*;
import lombok.Data;

import java.time.LocalDateTime;

@Data
public class CreateGymClassRequest {
    @NotBlank
    @Size(min = 2, max = 120)
    private String title;

    @Size(max = 400)
    private String description;

    @NotBlank
    @Size(max = 30)
    private String category;

    @NotBlank
    @Size(max = 80)
    private String coachName;

    private Long coachUserId;

    @Size(max = 60)
    private String room;

    @NotNull
    private LocalDateTime startTime;

    @Min(15)
    @Max(180)
    private Integer durationMinutes = 50;

    @Min(1)
    @Max(300)
    private Integer capacity = 20;
}
