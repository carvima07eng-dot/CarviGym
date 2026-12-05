package com.carvigym.api.workout.entity;

import com.carvigym.api.exercise.entity.Exercise;
import jakarta.persistence.*;
import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import lombok.*;

import java.time.LocalDateTime;

@Entity
@Table(name = "workout_sets", indexes = {
        @Index(name = "idx_workout_set_workout", columnList = "workout_id"),
        @Index(name = "idx_workout_set_exercise", columnList = "exercise_id")
})
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class WorkoutSet {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "workout_id", nullable = false)
    private Workout workout;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "exercise_id", nullable = false)
    private Exercise exercise;

    @NotNull
    @Column(nullable = false)
    private Integer setNumber;

    @NotNull
    @DecimalMin("0.0")
    @Column(nullable = false)
    private Double weight;

    @NotNull
    @Min(1)
    @Column(nullable = false)
    private Integer reps;

    @DecimalMin("1.0")
    @DecimalMax("10.0")
    private Double rpe;

    @Builder.Default
    @Enumerated(EnumType.STRING)
    @Column(name = "set_type", nullable = false, length = 16)
    private SetType setType = SetType.NORMAL;

    @Column(name = "superset_group", length = 8)
    private String supersetGroup;

    @Column(length = 255)
    private String notes;

    private Double estimated1RM;

    @Min(0)
    @Max(100)
    private Integer formScore;

    @Builder.Default
    @Column(nullable = false)
    private Boolean verified = false;

    private Double avgVelocity;

    @Column(length = 500)
    private String formFeedback;

    @Column(nullable = false)
    private LocalDateTime completedAt;

    public boolean isWarmup() {
        return setType == SetType.WARMUP;
    }

    public boolean isWorkingSet() {
        return setType == null || setType.isWorkingSet();
    }
}
