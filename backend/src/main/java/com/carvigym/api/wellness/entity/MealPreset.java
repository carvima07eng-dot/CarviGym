package com.carvigym.api.wellness.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDateTime;

@Entity
@Table(name = "meal_presets")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class MealPreset {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "user_id")
    private User user;

    @Column(nullable = false, length = 120)
    private String name;

    @Builder.Default
    @Enumerated(EnumType.STRING)
    @Column(name = "meal_type", nullable = false, length = 24)
    private MealType mealType = MealType.SNACK;

    @Column(nullable = false)
    private Integer calories;

    @Builder.Default
    @Column(name = "protein_g", nullable = false)
    private Integer proteinG = 0;

    @Builder.Default
    @Column(name = "carbs_g", nullable = false)
    private Integer carbsG = 0;

    @Builder.Default
    @Column(name = "fat_g", nullable = false)
    private Integer fatG = 0;

    @Builder.Default
    @Column(name = "use_count", nullable = false)
    private Integer useCount = 0;

    @Column(name = "created_at", nullable = false)
    private LocalDateTime createdAt;
}
