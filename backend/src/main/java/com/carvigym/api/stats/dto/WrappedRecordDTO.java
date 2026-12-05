package com.carvigym.api.stats.dto;

import com.fasterxml.jackson.annotation.JsonProperty;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class WrappedRecordDTO {
    private Long exerciseId;
    private String exerciseName;
    private double oneRM;
    private double previous;
    @JsonProperty("isFirstRecord")
    private boolean firstRecord;

    public WrappedRecordDTO(Long exerciseId, String exerciseName, double oneRM, double previous) {
        this(exerciseId, exerciseName, oneRM, previous, previous <= 0.0);
    }
}
