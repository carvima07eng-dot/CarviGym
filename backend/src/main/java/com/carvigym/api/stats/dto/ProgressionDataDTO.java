package com.carvigym.api.stats.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class ProgressionDataDTO {
    private Long workoutId;
    private LocalDateTime date;
    private Double weight;
    private Integer reps;
    private Double estimated1RM;
}
