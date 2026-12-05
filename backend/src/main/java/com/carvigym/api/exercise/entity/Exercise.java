package com.carvigym.api.exercise.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import lombok.*;

@Entity
@Table(name = "exercises", indexes = {
        @Index(name = "idx_exercise_muscle_group", columnList = "muscleGroup"),
        @Index(name = "idx_exercise_name", columnList = "name")
})
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class Exercise {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @NotBlank
    @Column(nullable = false)
    private String name;

    @NotNull
    @Enumerated(EnumType.STRING)
    @Column(nullable = false)
    private MuscleGroup muscleGroup;

    @NotNull
    @Enumerated(EnumType.STRING)
    @Column(nullable = false)
    private ExerciseCategory category;

    private String description;

    private String imageUrl;

    @Builder.Default
    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 24)
    private Equipment equipment = Equipment.MACHINE;

    @Builder.Default
    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 16)
    private Difficulty difficulty = Difficulty.INTERMEDIATE;

    @Enumerated(EnumType.STRING)
    @Column(name = "movement_pattern", length = 24)
    private MovementPattern movementPattern;

    @Column(name = "default_rest_seconds")
    private Integer defaultRestSeconds;

    @Builder.Default
    @Column(nullable = false)
    private Boolean archived = false;

    @Builder.Default
    @Column(nullable = false)
    private Boolean isDefault = false;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "created_by_id")
    private User createdBy;
}
