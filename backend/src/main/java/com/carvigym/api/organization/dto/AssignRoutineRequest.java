package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class AssignRoutineRequest {
    @NotNull
    private Long routineId;

    @Size(max = 400)
    private String coachNote;

    @Min(1)
    @Max(7)
    private Integer targetDaysPerWeek;

    private Boolean notifyViaChat;
}
