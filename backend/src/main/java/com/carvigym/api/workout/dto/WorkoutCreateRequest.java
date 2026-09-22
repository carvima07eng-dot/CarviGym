package com.carvigym.api.workout.dto;

import lombok.Data;

@Data
public class WorkoutCreateRequest {
    private String notes;
    private Boolean isLive;
}
