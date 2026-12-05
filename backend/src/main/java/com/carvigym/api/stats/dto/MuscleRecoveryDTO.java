package com.carvigym.api.stats.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class MuscleRecoveryDTO {
    private String muscleGroup;
    /** 0 = just destroyed, 100 = fully fresh. */
    private int recovery;
    /** FRESH, RECOVERING or FATIGUED. */
    private String status;
    private int hoursUntilFresh;
    private int hoursUntilFull;
    private String readyAtIso;
    private int recentSets;
    private LocalDateTime lastTrainedAt;
}
