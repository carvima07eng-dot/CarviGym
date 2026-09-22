package com.carvigym.api.ranking.entity;

import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import lombok.*;
import org.hibernate.annotations.UpdateTimestamp;

import java.time.LocalDateTime;

@Entity
@Table(name = "user_muscle_ranks",
        uniqueConstraints = @UniqueConstraint(columnNames = {"user_id", "muscleGroup"}),
        indexes = {
                @Index(name = "idx_umr_user", columnList = "user_id"),
                @Index(name = "idx_umr_muscle_group", columnList = "muscleGroup"),
                @Index(name = "idx_umr_rank_points", columnList = "rankPoints")
        })
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class UserMuscleRank {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "user_id", nullable = false)
    private User user;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false)
    private MuscleGroup muscleGroup;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false)
    @Builder.Default
    private Rank currentRank = Rank.BRONZE_1;

    @Builder.Default
    @Column(nullable = false)
    private Integer rankPoints = 0;

    @Builder.Default
    private Double best1RM = 0.0;

    @Builder.Default
    private Double totalVolume = 0.0;

    @UpdateTimestamp
    private LocalDateTime updatedAt;
}
