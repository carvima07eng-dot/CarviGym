package com.carvigym.api.workout.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;
import java.util.List;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class ExerciseSessionHistoryDTO {
    private Long workoutId;
    private LocalDateTime date;
    private String workoutNotes;
    private Double bestWorking1RM;
    private Double workingVolume;
    private List<ExerciseSessionSetDTO> sets;
}
