package com.carvigym.api.common.util;

public final class OneRMCalculator {

    private OneRMCalculator() {}

    public static double calculate(double weight, int reps) {
        if (reps <= 0 || weight <= 0) return 0;
        if (reps == 1) return weight;
        return weight * (1 + reps / 30.0);
    }
}
