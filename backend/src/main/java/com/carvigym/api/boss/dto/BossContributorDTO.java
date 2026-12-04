package com.carvigym.api.boss.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class BossContributorDTO {
    private Long userId;
    private String username;
    private String displayName;
    private String profileImageUrl;
    private double totalDamage;
    private int hits;
    private int criticalHits;
    private double sharePercent;
    private boolean me;
}
