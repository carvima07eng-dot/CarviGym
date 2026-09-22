package com.carvigym.api.routine.dto;

import jakarta.validation.constraints.NotNull;
import lombok.Data;

@Data
public class RoutineExerciseRequest {
    @NotNull private Long exerciseId;
    @NotNull private Integer targetSets;
    @NotNull private String targetReps;
    private Double targetWeight;
    private Integer restSeconds;
    private String notes;
}
