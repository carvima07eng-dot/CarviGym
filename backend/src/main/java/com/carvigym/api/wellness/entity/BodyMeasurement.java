package com.carvigym.api.wellness.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDate;
import java.time.LocalDateTime;

@Entity
@Table(
    name = "body_measurements",
    uniqueConstraints = @UniqueConstraint(name = "uk_body_meas_user_date", columnNames = {"user_id", "measured_on"})
)
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class BodyMeasurement {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "user_id", nullable = false)
    private User user;

    @Column(name = "measured_on", nullable = false)
    private LocalDate measuredOn;

    @Column(name = "weight_kg")
    private Double weightKg;

    @Column(name = "body_fat_pct")
    private Double bodyFatPct;

    @Column(name = "neck_cm")
    private Double neckCm;

    @Column(name = "shoulders_cm")
    private Double shouldersCm;

    @Column(name = "chest_cm")
    private Double chestCm;

    @Column(name = "waist_cm")
    private Double waistCm;

    @Column(name = "hips_cm")
    private Double hipsCm;

    @Column(name = "left_bicep_cm")
    private Double leftBicepCm;

    @Column(name = "right_bicep_cm")
    private Double rightBicepCm;

    @Column(name = "left_thigh_cm")
    private Double leftThighCm;

    @Column(name = "right_thigh_cm")
    private Double rightThighCm;

    @Column(name = "left_calf_cm")
    private Double leftCalfCm;

    @Column(name = "right_calf_cm")
    private Double rightCalfCm;

    @Column(length = 300)
    private String notes;

    @Column(name = "created_at", nullable = false)
    private LocalDateTime createdAt;
}
