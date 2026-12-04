package com.carvigym.api.boss.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class BossHitDTO {
    private Long id;
    private Long bossId;
    private String bossName;
    private double bossCurrentHp;
    private double bossMaxHp;
    private boolean bossDefeated;
    private boolean justDefeated;
    private Long userId;
    private String username;
    private String displayName;
    private double damage;
    private boolean critical;
    private boolean verifiedBonus;
    private boolean readinessBuff;
    private int rewardXp;
    private String headline;
    private LocalDateTime createdAt;
}
