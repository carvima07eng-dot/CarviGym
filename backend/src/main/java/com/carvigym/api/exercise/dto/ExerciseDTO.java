package com.carvigym.api.exercise.dto;

import com.carvigym.api.exercise.entity.ExerciseCategory;
import com.carvigym.api.exercise.entity.MuscleGroup;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class ExerciseDTO {
    private Long id;
    private String name;
    private MuscleGroup muscleGroup;
    private ExerciseCategory category;
    private String description;
    private String imageUrl;
    private Boolean isDefault;
}
