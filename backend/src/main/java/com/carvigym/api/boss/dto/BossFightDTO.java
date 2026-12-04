package com.carvigym.api.boss.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class BossFightDTO {
    private Long id;
    private LocalDate weekStart;
    private LocalDateTime weekEndsAt;
    private String name;
    private String title;
    private String theme;
    private double maxHp;
    private double currentHp;
    private double hpPercent;
    private boolean defeated;
    private LocalDateTime defeatedAt;
    private int rewardXp;
    private int totalContributors;
    private double myDamage;
    private List<BossContributorDTO> leaderboard;
    private List<BossHitDTO> recentHits;
}
