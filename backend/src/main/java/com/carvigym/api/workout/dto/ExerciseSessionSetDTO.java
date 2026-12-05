package com.carvigym.api.workout.dto;

import com.carvigym.api.workout.entity.SetType;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class ExerciseSessionSetDTO {
    private Long id;
    private Integer setNumber;
    private Double weight;
    private Integer reps;
    private Double rpe;
    private SetType setType;
    private Double estimated1RM;
    private String supersetGroup;
    private String notes;
    private Boolean verified;
    private Integer formScore;
}
