package com.carvigym.api.wellness.dto;

import com.carvigym.api.wellness.entity.MealType;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import lombok.Data;

import java.time.LocalDate;

@Data
public class AddMealRequest {
    private LocalDate date;

    @NotNull
    private MealType mealType;

    @NotBlank
    @Size(max = 120)
    private String name;

    @NotNull
    @Min(0)
    @Max(5000)
    private Integer calories;

    @Min(0)
    @Max(300)
    private Integer proteinG = 0;

    @Min(0)
    @Max(600)
    private Integer carbsG = 0;

    @Min(0)
    @Max(250)
    private Integer fatG = 0;
}
