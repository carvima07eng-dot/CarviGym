package com.carvigym.api.user.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDate;
import java.time.LocalDateTime;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class UserProfileDTO {
    private Long id;
    private String username;
    private String displayName;
    private String bio;
    private String profileImageUrl;
    private Boolean isOnline;
    private LocalDateTime lastSeen;
    private LocalDateTime createdAt;
    private long totalWorkouts;
    private int followersCount;
    private int followingCount;
    private boolean followedByMe;
    private String fitnessGoal;
    private String experienceLevel;
    private Integer weeklyGoal;
    private Boolean onboardingCompleted;
    private LocalDate deloadShieldUntil;
    private String profileVisibility;
    private String allowDmsFrom;
    private String avatarMorphology;
    private Integer customCaloriesTarget;
    private Integer customProteinTargetG;
    private Integer customCarbsTargetG;
    private Integer customFatTargetG;
    private Integer customWaterTargetMl;
    private String biologicalSex;
    private Integer birthYear;
    private String activityLevel;
}
