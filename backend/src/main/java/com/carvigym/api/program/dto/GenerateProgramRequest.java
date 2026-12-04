package com.carvigym.api.program.dto;

import com.carvigym.api.program.entity.ProgramGoal;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class GenerateProgramRequest {

    @Size(max = 120)
    private String name;

    @Size(max = 400)
    private String description;

    @NotNull
    private ProgramGoal goal;

    @NotNull
    @Min(4)
    @Max(12)
    private Integer durationWeeks = 6;

    @NotNull
    @Min(3)
    @Max(6)
    private Integer daysPerWeek = 4;

    @Size(max = 24)
    private String experienceLevel;

    private Boolean includeDeloadWeek = true;

    @Size(max = 300)
    private String coachNote;
}
