package com.carvigym.api.stats.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class PersonalRecordDTO {
    private Long exerciseId;
    private String exerciseName;
    private String muscleGroup;
    private Double best1RM;
    private Double maxWeight;
    private Integer maxReps;
    private Boolean verified;
    private Integer bestFormScore;
}
