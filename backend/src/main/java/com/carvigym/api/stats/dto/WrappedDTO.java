package com.carvigym.api.stats.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.util.List;

/** A month of training condensed into story-sized facts. */
@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class WrappedDTO {
    private int year;
    private int month;
    private String monthLabel;

    private int workouts;
    private int activeDays;
    private int minutes;
    private double volume;
    private int sets;
    private int reps;
    private int longestWorkoutMinutes;

    private int previousWorkouts;
    private double previousVolume;
    /** Null when the previous month had no volume to compare with. */
    private Integer volumeChangePct;

    private Long topExerciseId;
    private String topExercise;
    private int topExerciseSets;
    private double topExerciseVolume;
    private List<WrappedMuscleDTO> topMuscles;

    /** MONDAY..SUNDAY, null without workouts. */
    private String favoriteDay;
    /** MORNING, AFTERNOON, EVENING or NIGHT. */
    private String favoriteTime;

    private List<WrappedRecordDTO> records;
    private int longestStreak;
    private long xpEarned;
    private int level;
    /** Share of this month's active users with less volume, 0-100. */
    private int volumePercentile;

    private String archetype;
    private String archetypeDescription;
}
