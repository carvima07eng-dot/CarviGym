package com.carvigym.api.program.dto;

import com.fasterxml.jackson.annotation.JsonProperty;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class ProgramDayDTO {
    private Long id;
    private Integer weekNumber;
    private Integer dayNumber;
    private String title;
    private String focusMuscles;
    @JsonProperty("isDeload")
    private boolean isDeload;
    private Double intensityRpeTarget;
    private Double volumeMultiplier;
    private Long routineId;
    private String routineName;
    private Long completedWorkoutId;
    private LocalDateTime completedAt;
    private boolean completed;
}
