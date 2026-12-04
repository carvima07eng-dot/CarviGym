package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class UpdateCoachProfileRequest {
    @Size(max = 100)
    private String coachSpecialty;

    @Min(1)
    @Max(200)
    private Integer coachingCapacity;
}
