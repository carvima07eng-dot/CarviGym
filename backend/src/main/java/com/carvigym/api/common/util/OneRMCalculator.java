package com.carvigym.api.common.util;

public final class OneRMCalculator {

    private static final int MAX_EPLEY_REPS = 15;

    private OneRMCalculator() {}

    public static double calculate(double weight, int reps) {
        if (reps <= 0) return 0;
        // Bodyweight / zero-load sets: use reps as a comparable performance score
        // so PRs, progression and ghost mode are not invisible for calisthenics.
        if (weight == 0) return reps;
        if (weight < 0) return 0;
        if (reps == 1) return weight;
        int effectiveReps = Math.min(reps, MAX_EPLEY_REPS);
        return weight * (1 + effectiveReps / 30.0);
    }
}
