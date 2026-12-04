package com.carvigym.api.workout.entity;

import com.carvigym.api.exercise.entity.Exercise;
import jakarta.persistence.*;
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
    @Min(0)
    @Column(nullable = false)
    private Double weight;

    @NotNull
    @Min(1)
    @Column(nullable = false)
    private Integer reps;

    @Min(1)
    @Max(10)
    private Integer rpe;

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
}
