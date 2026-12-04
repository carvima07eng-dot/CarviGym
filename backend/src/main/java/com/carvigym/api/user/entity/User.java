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
}
