package com.carvigym.api.coach.dto;

import com.carvigym.api.program.entity.ProgramGoal;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class CoachMesocycleRequest {
    private ProgramGoal goal;

    @Min(4)
    @Max(12)
    private Integer durationWeeks;

    @Min(3)
    @Max(6)
    private Integer daysPerWeek;

    private Boolean includeDeloadWeek = true;

    @Size(max = 120)
    private String name;

    @Size(max = 300)
    private String notes;
}
