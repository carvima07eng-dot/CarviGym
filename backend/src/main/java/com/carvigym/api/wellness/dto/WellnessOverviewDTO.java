package com.carvigym.api.wellness.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.util.List;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class WellnessOverviewDTO {
    private DailyWellnessDTO today;
    private List<NutritionEntryDTO> meals;
    private List<DailyWellnessDTO> recentDays;
    private String coachInsight;
}
