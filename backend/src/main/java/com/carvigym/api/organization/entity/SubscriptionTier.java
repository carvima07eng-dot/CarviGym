package com.carvigym.api.organization.entity;

import java.util.Arrays;
import java.util.List;

public enum SubscriptionTier {
    STARTER(100, 3, 79.0, 790.0),
    PRO(500, 15, 249.0, 2490.0),
    ENTERPRISE(5000, 100, 599.0, 5990.0);

    private final int maxMembers;
    private final int maxStaffSeats;
    private final double monthlySaaSPriceEur;
    private final double annualSaaSPriceEur;

    SubscriptionTier(int maxMembers, int maxStaffSeats, double monthlySaaSPriceEur, double annualSaaSPriceEur) {
        this.maxMembers = maxMembers;
        this.maxStaffSeats = maxStaffSeats;
        this.monthlySaaSPriceEur = monthlySaaSPriceEur;
        this.annualSaaSPriceEur = annualSaaSPriceEur;
    }

    public int getMaxMembers() {
        return maxMembers;
    }

    public int getMaxStaffSeats() {
        return maxStaffSeats;
    }

    public double getMonthlySaaSPriceEur() {
        return monthlySaaSPriceEur;
    }

    public double getAnnualSaaSPriceEur() {
        return annualSaaSPriceEur;
    }

    public boolean includes(OrganizationFeature feature) {
        return this.ordinal() >= feature.getRequiredTier().ordinal();
    }

    public List<OrganizationFeature> includedFeatures() {
        return Arrays.stream(OrganizationFeature.values())
                .filter(this::includes)
                .toList();
    }
}
