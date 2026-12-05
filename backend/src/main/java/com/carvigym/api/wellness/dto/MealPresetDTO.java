package com.carvigym.api.wellness.dto;

import com.carvigym.api.wellness.entity.MealType;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class MealPresetDTO {
    private Long id;
    private String name;
    private MealType mealType;
    private Integer calories;
    private Integer proteinG;
    private Integer carbsG;
    private Integer fatG;
    private Integer useCount;
    private boolean global;
    private LocalDateTime createdAt;
}
