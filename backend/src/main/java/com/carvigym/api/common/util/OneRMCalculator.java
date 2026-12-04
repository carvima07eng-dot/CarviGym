package com.carvigym.api.common.util;

public final class OneRMCalculator {

    private static final int MAX_EPLEY_REPS = 15;

    private OneRMCalculator() {}

    public static double calculate(double weight, int reps) {
        if (reps <= 0 || weight <= 0) return 0;
        if (reps == 1) return weight;
        int effectiveReps = Math.min(reps, MAX_EPLEY_REPS);
        return weight * (1 + effectiveReps / 30.0);
    }
}
