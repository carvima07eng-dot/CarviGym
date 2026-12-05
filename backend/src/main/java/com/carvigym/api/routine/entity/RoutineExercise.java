package com.carvigym.api.routine.entity;

import com.carvigym.api.exercise.entity.Exercise;
import jakarta.persistence.*;
import lombok.*;

@Entity
@Table(name = "routine_exercises")
@Getter @Setter @NoArgsConstructor @AllArgsConstructor @Builder
public class RoutineExercise {

    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "routine_id", nullable = false)
    private Routine routine;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "exercise_id", nullable = false)
    private Exercise exercise;

    @Column(nullable = false)
    private Integer orderIndex;

    @Column(nullable = false)
    private Integer targetSets;

    @Column(nullable = false)
    private String targetReps;

    private Double targetWeight;

    @Builder.Default @Column(nullable = false)
    private Integer restSeconds = 90;

    @Column(name = "superset_group", length = 8)
    private String supersetGroup;

    private String notes;
}
