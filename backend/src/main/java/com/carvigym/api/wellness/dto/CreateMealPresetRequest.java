package com.carvigym.api.wellness.dto;

import com.carvigym.api.wellness.entity.MealType;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class CreateMealPresetRequest {

    @NotBlank(message = "El nombre de la plantilla es obligatorio")
    @Size(min = 2, max = 120)
    private String name;

    private MealType mealType = MealType.SNACK;

    @NotNull
    @Min(1)
    @Max(5000)
    private Integer calories;

    @Min(0)
    @Max(400)
    private Integer proteinG = 0;

    @Min(0)
    @Max(800)
    private Integer carbsG = 0;

    @Min(0)
    @Max(300)
    private Integer fatG = 0;
}
