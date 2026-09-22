package com.carvigym.api.workout.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;
import java.util.List;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class WorkoutDTO {
    private Long id;
    private Long userId;
    private LocalDateTime startedAt;
    private LocalDateTime finishedAt;
    private String notes;
    private Boolean isLive;
    private Integer durationMinutes;
    private Double totalVolume;
    private List<WorkoutSetDTO> sets;
}
