package com.carvigym.api.gamification.dto;

import com.carvigym.api.stats.dto.MuscleDistributionDTO;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.util.List;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class WeeklySummaryDTO {
    private int totalWorkouts;
    private double totalVolume;
    private List<String> newPRs;
    private List<MuscleDistributionDTO> muscleDistribution;
    private double volumeChangePercent;
    private int currentStreak;
}
