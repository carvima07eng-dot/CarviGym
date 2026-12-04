package com.carvigym.api.organization.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.util.List;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class OrganizationDetailDTO {
    private OrganizationSummaryDTO organization;
    private int occupancyPercent;
    private long checkInsToday;
    private List<GymClassDTO> upcomingClasses;
    private List<ClubAnnouncementDTO> announcements;
    private List<ClubLeaderboardEntryDTO> leaderboard;
    private MyCoachingPlanDTO myCoachingPlan;
}
