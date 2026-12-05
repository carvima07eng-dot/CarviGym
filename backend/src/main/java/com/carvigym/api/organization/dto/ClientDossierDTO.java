package com.carvigym.api.organization.dto;

import com.carvigym.api.organization.entity.MembershipStatus;
import com.carvigym.api.program.dto.TrainingProgramDTO;
import com.carvigym.api.routine.dto.RoutineDTO;
import com.carvigym.api.stats.dto.PersonalRecordDTO;
import com.carvigym.api.stats.dto.RecoveryDTO;
import com.carvigym.api.wellness.dto.BodyMeasurementOverviewDTO;
import com.carvigym.api.wellness.dto.DailyWellnessDTO;
import com.carvigym.api.workout.dto.WorkoutSummaryDTO;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class ClientDossierDTO {
    private Long organizationId;
    private Long userId;
    private String username;
    private String displayName;
    private String profileImageUrl;
    private String fitnessGoal;
    private String experienceLevel;
    private MembershipStatus membershipStatus;
    private String department;
    private Long assignedCoachUserId;
    private String assignedCoachName;
    private Integer targetWorkoutsPerWeek;
    private Double targetWeightKg;
    private Integer targetCalories;
    private Integer targetProteinG;
    private String bodyGoalSummary;
    private LocalDate goalTargetDate;
    private LocalDateTime lastCoachCheckinAt;
    private Integer currentStreak;
    private boolean wellnessConsentGranted;
    private String waiverStatus;
    private boolean parqRiskFlagged;
    private String emergencyContactName;
    private String emergencyContactPhone;
    private String emergencyContactRelation;
    private Integer ptCreditsRemaining;
    private List<PtSessionPackDTO> activePtPacks;
    private TrainingProgramDTO activeProgram;
    private BodyMeasurementOverviewDTO bodyMeasurements;
    private MemberCheckInAnalyticsDTO checkInAnalytics;
    private List<WorkoutSummaryDTO> recentWorkouts;
    private List<PersonalRecordDTO> personalRecords;
    private RecoveryDTO recovery;
    private List<DailyWellnessDTO> recentWellness7d;
    private List<AssignedRoutineAdherenceDTO> assignedRoutines;
    private List<CoachingNoteDTO> notes;
    private List<CoachingNudgeDTO> recentNudges;

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class AssignedRoutineAdherenceDTO {
        private RoutineDTO routine;
        private int targetDaysPerWeek;
        private long completedThisWeek;
        private long completedLast30d;
        private int weeklyAdherencePct;
    }
}
