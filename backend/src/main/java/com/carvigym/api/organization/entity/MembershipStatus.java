package com.carvigym.api.organization.entity;

public enum MembershipStatus {
    ACTIVE,
    TRIAL,
    PENDING,
    PAUSED,
    EXPIRED,
    LEFT;

    public boolean canCheckIn() {
        return this == ACTIVE || this == TRIAL;
    }

    public boolean isStaffOperational() {
        return this == ACTIVE;
    }

    public boolean countsAsActiveSeat() {
        return this == ACTIVE || this == TRIAL;
    }

    public boolean isBlockedFromSelfRejoin() {
        return this == EXPIRED || this == PAUSED;
    }
}
