package com.carvigym.api.stats.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.util.List;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class StrengthStandardsDTO {
    private double bodyWeightKg;
    private int overallScore;
    private String overallTier;
    private double powerTotalKg;
    private double dotsScore;
    private List<LiftStandardDTO> lifts;
}
