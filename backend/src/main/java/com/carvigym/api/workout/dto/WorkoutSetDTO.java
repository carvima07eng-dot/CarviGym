package com.carvigym.api.workout.dto;

import com.carvigym.api.workout.entity.SetType;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class WorkoutSetDTO {
    private Long id;
    private Long exerciseId;
    private String exerciseName;
    private String muscleGroup;
    private Integer setNumber;
    private Double weight;
    private Integer reps;
    private Double rpe;
    private SetType setType;
    private String supersetGroup;
    private String notes;
    private Double estimated1RM;
    private Integer formScore;
    private Boolean verified;
    private Double avgVelocity;
    private String formFeedback;
    private LocalDateTime completedAt;
}
