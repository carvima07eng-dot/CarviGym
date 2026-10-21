package com.carvigym.api.stats.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class SuggestedExerciseDTO {
    private Long exerciseId;
    private String name;
    private String muscleGroup;
    private String category;
    private int sets;
    private int reps;
    private int restSeconds;
}
