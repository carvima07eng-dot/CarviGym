package com.carvigym.api.workout.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class WorkoutSummaryDTO {
    private Long id;
    private LocalDateTime startedAt;
    private LocalDateTime finishedAt;
    private Integer durationMinutes;
    private Double totalVolume;
    private int totalSets;
    private int workingSetsCount;
    private int warmupSetsCount;
    private int exerciseCount;
    private Long routineId;
    private String routineName;
}
