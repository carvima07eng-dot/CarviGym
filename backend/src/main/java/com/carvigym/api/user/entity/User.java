package com.carvigym.api.user.entity;

import jakarta.persistence.*;
import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import lombok.*;
import org.hibernate.annotations.CreationTimestamp;
import org.hibernate.annotations.UpdateTimestamp;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.Locale;

@Entity
@Table(name = "users")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class User {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @NotBlank
    @Size(min = 3, max = 20)
    @Column(unique = true, nullable = false, length = 20)
    private String username;

    @Column(name = "username_normalized", unique = true, nullable = false, length = 20)
    private String usernameNormalized;

    @NotBlank
    @Email
    @Column(unique = true, nullable = false)
    private String email;

    @NotBlank
    @Column(nullable = false)
    private String passwordHash;

    @Size(max = 50)
    @Column(length = 50)
    private String displayName;

    @Size(max = 300)
    @Column(length = 300)
    private String bio;

    private String profileImageUrl;

    /** STRENGTH, HYPERTROPHY, FAT_LOSS, ENDURANCE or GENERAL */
    @Column(length = 20)
    private String fitnessGoal;

    /** BEGINNER, INTERMEDIATE or ADVANCED */
    @Column(length = 20)
    private String experienceLevel;

    // DB-level defaults so ddl-auto=update can add the columns to tables with existing users
    @Builder.Default
    @Column(nullable = false, columnDefinition = "INTEGER DEFAULT 3 NOT NULL")
    private Integer weeklyGoal = 3;

    @Builder.Default
    @Column(nullable = false, columnDefinition = "BOOLEAN DEFAULT FALSE NOT NULL")
    private Boolean onboardingCompleted = false;

    @CreationTimestamp
    @Column(updatable = false)
    private LocalDateTime createdAt;

    @UpdateTimestamp
    private LocalDateTime updatedAt;

    @Builder.Default
    @Column(nullable = false)
    private Boolean isOnline = false;

    private LocalDateTime lastSeen;

    private LocalDate deloadShieldUntil;

    private LocalDate deloadShieldLastUsed;

    @Builder.Default
    @Column(name = "is_demo", nullable = false)
    private Boolean isDemo = false;

    @Builder.Default
    @Column(name = "token_version", nullable = false)
    private Integer tokenVersion = 0;

    /** PUBLIC, FRIENDS_ONLY or PRIVATE */
    @Builder.Default
    @Column(name = "profile_visibility", nullable = false, length = 20)
    private String profileVisibility = "PUBLIC";

    /** EVERYONE, FRIENDS_ONLY or NONE */
    @Builder.Default
    @Column(name = "allow_dms_from", nullable = false, length = 24)
    private String allowDmsFrom = "EVERYONE";

    /** ATHLETIC, LEAN, POWER or BALANCED */
    @Builder.Default
    @Column(name = "avatar_morphology", nullable = false, length = 20)
    private String avatarMorphology = "ATHLETIC";

    @Column(name = "custom_calories_target")
    private Integer customCaloriesTarget;

    @Column(name = "custom_protein_target_g")
    private Integer customProteinTargetG;

    @Column(name = "custom_carbs_target_g")
    private Integer customCarbsTargetG;

    @Column(name = "custom_fat_target_g")
    private Integer customFatTargetG;

    @Column(name = "custom_water_target_ml")
    private Integer customWaterTargetMl;

    @Column(name = "biological_sex", length = 16)
    private String biologicalSex;

    @Column(name = "birth_year")
    private Integer birthYear;

    @Column(name = "activity_level", length = 24)
    private String activityLevel;

    @PrePersist
    @PreUpdate
    void normalizeFields() {
        if (this.username != null) {
            this.usernameNormalized = this.username.trim().toLowerCase(Locale.ROOT);
        }
        if (this.tokenVersion == null) {
            this.tokenVersion = 0;
        }
        if (this.profileVisibility == null) {
            this.profileVisibility = "PUBLIC";
        }
        if (this.allowDmsFrom == null) {
            this.allowDmsFrom = "EVERYONE";
        }
        if (this.avatarMorphology == null) {
            this.avatarMorphology = "ATHLETIC";
        }
    }
}
