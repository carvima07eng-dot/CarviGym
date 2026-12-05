package com.carvigym.api.organization.dto;

import com.carvigym.api.boss.dto.BossHitDTO;
import com.carvigym.api.organization.entity.OrganizationType;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;
import java.util.List;

/**
 * Public-display-safe TV wallboard payload (strictly ZERO financial/MRR or churn PII).
 */
@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class WallboardDTO {
    private Long organizationId;
    private String name;
    private OrganizationType orgType;
    private String tagline;
    private String logoUrl;
    private String brandColor;
    private String secondaryColor;
    private String joinQrPayload;
    private long liveOccupancy;
    private int maxCapacity;
    private int occupancyPercent;
    private long checkInsToday;
    private String leaderboardWindow;
    private List<ClubLeaderboardEntryDTO> leaderboard;
    private List<GymClassDTO> upcomingClasses;
    private List<ClubAnnouncementDTO> announcements;
    private BossWallboardDTO bossFight;
    private LocalDateTime generatedAt;

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class BossWallboardDTO {
        private Long bossId;
        private String name;
        private String title;
        private String theme;
        private double currentHp;
        private double maxHp;
        private double hpPercent;
        private boolean defeated;
        private double clubTotalDamage;
        private List<BossHitDTO> recentClubHits;
    }
}
