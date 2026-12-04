package com.carvigym.api.stats.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDate;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class HeatmapDayDTO {
    private LocalDate date;
    private int workouts;
    private int sets;
    private double volumeKg;
    private int intensityLevel;
    private Integer readinessScore;
}
