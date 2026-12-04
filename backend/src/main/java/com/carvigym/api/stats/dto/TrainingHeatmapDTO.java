package com.carvigym.api.stats.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDate;
import java.util.List;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class TrainingHeatmapDTO {
    private int weeks;
    private LocalDate startDate;
    private LocalDate endDate;
    private int totalWorkouts;
    private double totalVolumeKg;
    private int activeDays;
    private int longestStreakInWindow;
    private double bestDayVolumeKg;
    private List<HeatmapDayDTO> days;
}
