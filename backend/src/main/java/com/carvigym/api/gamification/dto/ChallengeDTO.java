package com.carvigym.api.gamification.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDate;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class ChallengeDTO {
    private Long id;
    private String title;
    private String description;
    private String type;
    private String scope;
    private String targetMetric;
    private String targetMuscleGroup;
    private String targetExerciseName;
    private LocalDate startDate;
    private LocalDate endDate;
    private int participantCount;
    private boolean joined;
    private Double myProgress;
    private Long organizationId;
    private String organizationName;
    private String teamMode;
    private Double targetValue;
    private Integer rewardXp;
    private Boolean rewardClaimed;
}
