package com.carvigym.api.wellness.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDate;
import java.time.LocalDateTime;

@Entity
@Table(
    name = "daily_wellness_logs",
    uniqueConstraints = @UniqueConstraint(name = "uk_wellness_user_date", columnNames = {"user_id", "log_date"})
)
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class DailyWellnessLog {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "user_id", nullable = false)
    private User user;

    @Column(name = "log_date", nullable = false)
    private LocalDate logDate;

    @Builder.Default
    @Column(name = "calories_consumed", nullable = false)
    private Integer caloriesConsumed = 0;

    @Builder.Default
    @Column(name = "calories_target", nullable = false)
    private Integer caloriesTarget = 2300;

    @Builder.Default
    @Column(name = "protein_g", nullable = false)
    private Integer proteinG = 0;

    @Builder.Default
    @Column(name = "protein_target_g", nullable = false)
    private Integer proteinTargetG = 155;

    @Builder.Default
    @Column(name = "carbs_g", nullable = false)
    private Integer carbsG = 0;

    @Builder.Default
    @Column(name = "carbs_target_g", nullable = false)
    private Integer carbsTargetG = 240;

    @Builder.Default
    @Column(name = "fat_g", nullable = false)
    private Integer fatG = 0;

    @Builder.Default
    @Column(name = "fat_target_g", nullable = false)
    private Integer fatTargetG = 70;

    @Builder.Default
    @Column(name = "water_ml", nullable = false)
    private Integer waterMl = 0;

    @Builder.Default
    @Column(name = "water_target_ml", nullable = false)
    private Integer waterTargetMl = 2800;

    @Builder.Default
    @Column(name = "sleep_hours", nullable = false)
    private Double sleepHours = 0.0;

    @Builder.Default
    @Column(name = "energy_level", nullable = false)
    private Integer energyLevel = 3;

    @Builder.Default
    @Column(name = "stress_level", nullable = false)
    private Integer stressLevel = 2;

    @Column(name = "body_weight_kg")
    private Double bodyWeightKg;

    @Builder.Default
    @Column(name = "steps", nullable = false)
    private Integer steps = 0;

    @Column(name = "notes", length = 400)
    private String notes;

    @Column(name = "updated_at", nullable = false)
    private LocalDateTime updatedAt;

    @Builder.Default
    @Column(name = "wellbeing_check_in_logged", nullable = false)
    private Boolean wellbeingCheckInLogged = false;

    @Column(name = "soreness_level")
    private Integer sorenessLevel;
}
