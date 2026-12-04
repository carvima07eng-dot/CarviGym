package com.carvigym.api.program.dto;

import com.fasterxml.jackson.annotation.JsonProperty;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.util.List;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class ProgramWeekDTO {
    private Integer weekNumber;
    @JsonProperty("isDeload")
    private boolean isDeload;
    private Double intensityRpeTarget;
    private Double volumeMultiplier;
    private int completedDays;
    private int totalDays;
    private boolean completed;
    private List<ProgramDayDTO> days;
}
