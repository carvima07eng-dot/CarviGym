package com.carvigym.api.routine.dto;

import lombok.*;

@Data @AllArgsConstructor @NoArgsConstructor @Builder
public class RoutineExerciseDTO {
    private Long id;
    private Long exerciseId;
    private String exerciseName;
    private String muscleGroup;
    private Integer orderIndex;
    private Integer targetSets;
    private String targetReps;
    private Double targetWeight;
    private Integer restSeconds;
    private String supersetGroup;
    private String notes;
}
