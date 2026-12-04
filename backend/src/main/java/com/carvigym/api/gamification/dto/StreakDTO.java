package com.carvigym.api.gamification.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDate;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class StreakDTO {
    private Integer currentStreak;
    private Integer longestStreak;
    private LocalDate lastWorkoutDate;
    private Double multiplier;
    private boolean frozenByWellness;
}
