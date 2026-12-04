package com.carvigym.api.wellness.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDate;
import java.time.LocalDateTime;

@Entity
@Table(name = "nutrition_entries")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class NutritionEntry {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "user_id", nullable = false)
    private User user;

    @Column(name = "log_date", nullable = false)
    private LocalDate logDate;

    @Enumerated(EnumType.STRING)
    @Column(name = "meal_type", nullable = false, length = 20)
    private MealType mealType;

    @Column(name = "name", nullable = false, length = 120)
    private String name;

    @Column(name = "calories", nullable = false)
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

    @Column(name = "created_at", nullable = false)
    private LocalDateTime createdAt;
}
