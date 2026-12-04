package com.carvigym.api.organization.dto;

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
public class MyCoachingPlanDTO {
    private Long organizationId;
    private Long coachUserId;
    private String coachName;
    private String coachSpecialty;
    private String coachAvatarUrl;
    private Integer targetWorkoutsPerWeek;
    private Double targetWeightKg;
    private Integer targetCalories;
    private Integer targetProteinG;
    private String bodyGoalSummary;
    private LocalDate goalTargetDate;
    private LocalDateTime lastCoachCheckinAt;
    private List<ClientDossierDTO.AssignedRoutineAdherenceDTO> assignedRoutines;
    private List<CoachingNoteDTO> sharedNotes;
    private List<CoachingNudgeDTO> recentNudges;
}
