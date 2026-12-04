package com.carvigym.api.organization.dto;

import com.carvigym.api.organization.entity.MembershipStatus;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;
import java.util.List;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class CoachingRosterDTO {
    private Long organizationId;
    private List<CoachSummaryDTO> coaches;
    private List<ClientRosterCardDTO> clients;

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class CoachSummaryDTO {
        private Long userId;
        private String username;
        private String displayName;
        private String profileImageUrl;
        private String role;
        private String specialty;
        private int capacity;
        private long assignedClients;
        private double utilizationPct;
    }

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class ClientRosterCardDTO {
        private Long userId;
        private String username;
        private String displayName;
        private String profileImageUrl;
        private MembershipStatus membershipStatus;
        private String department;
        private Long assignedCoachUserId;
        private String assignedCoachName;
        private Integer targetWorkoutsPerWeek;
        private long workoutsThisWeek;
        private long workoutsLast30d;
        private int weeklyAdherencePct;
        private Integer currentStreak;
        private Integer latestReadinessScore;
        private LocalDateTime lastWorkoutAt;
        private LocalDateTime lastCoachCheckinAt;
        private long pinnedNotesCount;
        private String activeAssignedRoutineName;
        private String churnRiskLevel;
        private int churnRiskScore;
    }
}
