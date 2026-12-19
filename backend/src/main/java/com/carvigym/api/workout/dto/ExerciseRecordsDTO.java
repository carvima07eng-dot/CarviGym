package com.carvigym.api.workout.dto;

import java.time.LocalDateTime;

/** Lifetime records, including workouts outside the recent history window. */
public record ExerciseRecordsDTO(
        Long ghostWorkoutId,
        LocalDateTime ghostDate,
        Double ghostVolume,
        Double ghostBest1RM,
        Double best1RM
) {}
