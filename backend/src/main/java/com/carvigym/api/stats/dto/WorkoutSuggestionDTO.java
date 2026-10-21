package com.carvigym.api.stats.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.util.List;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class WorkoutSuggestionDTO {
    /** PUSH, PULL, LEGS, ARMS_CORE or REST. */
    private String type;
    private String title;
    private String reason;
    /** Average recovery of the muscles it trains. */
    private int readiness;
    private List<String> muscles;
    private List<SuggestedExerciseDTO> exercises;
}
