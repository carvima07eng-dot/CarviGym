package com.carvigym.api.stats.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class LiftStandardDTO {
    private String liftKey;
    private String liftName;
    private String muscleGroup;
    private double best1RmKg;
    private double bodyWeightRatio;
    private String tier;
    private double tierProgressPct;
    private String nextTierName;
    private double kgToNextTier;
    private boolean verified;
}
