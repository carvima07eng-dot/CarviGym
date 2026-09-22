package com.carvigym.api.ranking.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class UserRankDTO {
    private String muscleGroup;
    private String currentRank;
    private Integer rankPoints;
    private Double best1RM;
    private Double totalVolume;
    private Integer nextRankPoints;
    private Double progressToNextRank;
}
