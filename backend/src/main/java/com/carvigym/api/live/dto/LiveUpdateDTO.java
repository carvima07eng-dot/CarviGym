package com.carvigym.api.live.dto;

import lombok.Data;

@Data
public class LiveUpdateDTO {
    private String type;
    private Long workoutId;
    private Long userId;
    private String username;
    private Long exerciseId;
    private String exerciseName;
    private Double weight;
    private Integer reps;
    private Double estimated1RM;
    private Long elapsedSeconds;
    private Double totalVolume;
}
