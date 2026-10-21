package com.carvigym.api.stats.dto;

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
}
