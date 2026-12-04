package com.carvigym.api.stats.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDate;
import java.util.List;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class BiomechanicsDTO {
    private int pushSets;
    private int pullSets;
    private double pushPullRatio;
    private int upperSets;
    private int lowerSets;
    private double upperLowerRatio;
    private int setsLast7Days;
    private int balanceScore;
    private List<String> alerts;
    private boolean deloadRecommended;
    private boolean deloadShieldActive;
    private LocalDate deloadShieldUntil;
    private int deloadCooldownDays;
}
