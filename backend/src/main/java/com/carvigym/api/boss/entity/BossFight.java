package com.carvigym.api.boss.entity;

import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDate;
import java.time.LocalDateTime;

@Entity
@Table(name = "boss_fights")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class BossFight {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false, unique = true)
    private LocalDate weekStart;

    @Column(nullable = false, length = 120)
    private String name;

    @Column(nullable = false, length = 180)
    private String title;

    @Column(nullable = false, length = 40)
    private String theme;

    @Column(nullable = false)
    private Double maxHp;

    @Column(nullable = false)
    private Double currentHp;

    @Builder.Default
    @Column(nullable = false)
    private Boolean defeated = false;

    private LocalDateTime defeatedAt;

    @Builder.Default
    @Column(nullable = false)
    private Integer rewardXp = 250;

    @Column(nullable = false)
    private LocalDateTime createdAt;
}
