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
public class RecoveryDTO {
    /** Average recovery across every muscle group. */
    private int overall;
    private RecoverySummaryDTO readinessSummary;
    private List<MuscleRecoveryDTO> muscles;
    private WorkoutSuggestionDTO suggestion;
    private BiomechanicsDTO biomechanics;
}
