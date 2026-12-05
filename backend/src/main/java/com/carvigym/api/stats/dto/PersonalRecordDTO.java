package com.carvigym.api.stats.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.util.List;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class PersonalRecordDTO {
    private Long exerciseId;
    private String exerciseName;
    private String muscleGroup;
    private Double best1RM;
    private Double previousBest1RM;
    private Double delta1RM;
    private Double deltaPercent;
    private Integer prCount;
    private List<PrSparklinePointDTO> sparkline;
    private Double maxWeight;
    private Integer maxReps;
    private Boolean verified;
    private Integer bestFormScore;
}
