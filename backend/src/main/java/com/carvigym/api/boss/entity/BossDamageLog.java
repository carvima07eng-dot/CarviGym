package com.carvigym.api.boss.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDateTime;

@Entity
@Table(name = "boss_damage_logs", indexes = {
        @Index(name = "idx_boss_damage_boss_created", columnList = "boss_id, created_at"),
        @Index(name = "idx_boss_damage_boss_user", columnList = "boss_id, user_id")
})
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class BossDamageLog {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "boss_id", nullable = false)
    private BossFight boss;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "user_id", nullable = false)
    private User user;

    private Long workoutId;

    @Column(nullable = false)
    private Double damage;

    @Builder.Default
    @Column(name = "is_critical", nullable = false)
    private Boolean isCritical = false;

    @Builder.Default
    @Column(name = "verified_bonus", nullable = false)
    private Boolean verifiedBonus = false;

    @Column(nullable = false, length = 255)
    private String headline;

    @Column(nullable = false)
    private LocalDateTime createdAt;
}
