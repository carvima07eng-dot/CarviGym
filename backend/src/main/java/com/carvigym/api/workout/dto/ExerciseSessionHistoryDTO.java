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
    /** Included only on the most recent session of each exercise. */
    @com.fasterxml.jackson.annotation.JsonInclude(com.fasterxml.jackson.annotation.JsonInclude.Include.NON_NULL)
    private ExerciseRecordsDTO records;
}
