package com.carvigym.api.wellness.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class TdeeCalculatorResponse {
    private int bmr;
    private int tdee;
    private int targetCalories;
    private int proteinG;
    private int carbsG;
    private int fatG;
    private int waterMl;
    private String goal;
    private String activityLevel;
    private String biologicalSex;
    private boolean appliedToProfile;
}
