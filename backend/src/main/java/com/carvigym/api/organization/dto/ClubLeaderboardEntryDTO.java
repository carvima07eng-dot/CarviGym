package com.carvigym.api.organization.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class ClubLeaderboardEntryDTO {
    private int position;
    private Long userId;
    private String username;
    private String displayName;
    private String profileImageUrl;
    private String department;
    private long workouts30d;
    private long checkIns30d;
    private double volume30d;
    private Integer avgFormScore;
    private boolean me;
}
