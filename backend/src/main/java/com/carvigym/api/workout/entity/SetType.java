package com.carvigym.api.workout.entity;

public enum SetType {
    NORMAL,
    WARMUP,
    DROPSET,
    FAILURE;

    public boolean isWorkingSet() {
        return this != WARMUP;
    }
}
