package com.carvigym.api.ranking.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class LeaderboardDTO {
    private int position;
    private Long userId;
    private String username;
    private String displayName;
    private String profileImageUrl;
    private String currentRank;
    private Integer rankPoints;
    private Double best1RM;
}
