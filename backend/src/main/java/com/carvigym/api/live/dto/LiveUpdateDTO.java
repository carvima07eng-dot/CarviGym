package com.carvigym.api.live.dto;

import com.carvigym.api.workout.entity.SetType;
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
    private Double rpe;
    private SetType setType;
    private String supersetGroup;
    private String notes;
    private Double estimated1RM;
    private Long elapsedSeconds;
    private Double totalVolume;
}
