package com.carvigym.api.program.entity;

import com.carvigym.api.routine.entity.Routine;
import com.carvigym.api.workout.entity.Workout;
import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDateTime;

@Entity
@Table(
    name = "program_days",
    uniqueConstraints = @UniqueConstraint(name = "uk_program_day_slot", columnNames = {"program_id", "week_number", "day_number"})
)
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class ProgramDay {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "program_id", nullable = false)
    private TrainingProgram program;

    @Column(name = "week_number", nullable = false)
    private Integer weekNumber;

    @Column(name = "day_number", nullable = false)
    private Integer dayNumber;

    @Column(nullable = false, length = 120)
    private String title;

    @Column(name = "focus_muscles", length = 120)
    private String focusMuscles;

    @Builder.Default
    @Column(name = "is_deload", nullable = false)
    private Boolean isDeload = false;

    @Builder.Default
    @Column(name = "intensity_rpe_target", nullable = false)
    private Double intensityRpeTarget = 8.0;

    @Builder.Default
    @Column(name = "volume_multiplier", nullable = false)
    private Double volumeMultiplier = 1.0;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "routine_id")
    private Routine routine;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "completed_workout_id")
    private Workout completedWorkout;

    @Column(name = "completed_at")
    private LocalDateTime completedAt;
}
