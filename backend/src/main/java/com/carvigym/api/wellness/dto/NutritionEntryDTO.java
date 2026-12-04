package com.carvigym.api.wellness.dto;

import com.carvigym.api.wellness.entity.MealType;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDate;
import java.time.LocalDateTime;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class NutritionEntryDTO {
    private Long id;
    private LocalDate logDate;
    private MealType mealType;
    private String name;
    private Integer calories;
    private Integer proteinG;
    private Integer carbsG;
    private Integer fatG;
    private LocalDateTime createdAt;
}
