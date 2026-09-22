package com.carvigym.api.gamification.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class ChallengeLeaderboardDTO {
    private int position;
    private Long userId;
    private String username;
    private String displayName;
    private String profileImageUrl;
    private Double currentValue;
}
