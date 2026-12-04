package com.carvigym.api.organization.entity;

public enum OrganizationType {
    GYM("GYM", "#7C5CFF", "#00D9FF", 80, 49.0, true, "Dirección del Club", "Plan Ilimitado"),
    CORPORATE("CORP", "#00B4D8", "#22D39B", 120, 18.0, false, "Dirección RRHH / Wellness", "Beneficio Empleado"),
    STUDIO("STU", "#FF5C8A", "#FFB703", 30, 89.0, true, "Dirección Boutique / PT", "Membresía Boutique"),
    CHAIN("CHN", "#6366F1", "#14B8A6", 200, 54.0, true, "Dirección Multi-Sede", "Pase Multi-Club");

    private final String invitePrefix;
    private final String defaultBrandColor;
    private final String defaultSecondaryColor;
    private final int defaultMaxCapacity;
    private final double defaultMonthlyFeeEur;
    private final boolean defaultPublicDirectory;
    private final String ownerPlanName;
    private final String memberPlanName;

    OrganizationType(String invitePrefix, String defaultBrandColor, String defaultSecondaryColor,
                     int defaultMaxCapacity, double defaultMonthlyFeeEur, boolean defaultPublicDirectory,
                     String ownerPlanName, String memberPlanName) {
        this.invitePrefix = invitePrefix;
        this.defaultBrandColor = defaultBrandColor;
        this.defaultSecondaryColor = defaultSecondaryColor;
        this.defaultMaxCapacity = defaultMaxCapacity;
        this.defaultMonthlyFeeEur = defaultMonthlyFeeEur;
        this.defaultPublicDirectory = defaultPublicDirectory;
        this.ownerPlanName = ownerPlanName;
        this.memberPlanName = memberPlanName;
    }

    public String getInvitePrefix() {
        return invitePrefix;
    }

    public String getDefaultBrandColor() {
        return defaultBrandColor;
    }

    public String getDefaultSecondaryColor() {
        return defaultSecondaryColor;
    }

    public int getDefaultMaxCapacity() {
        return defaultMaxCapacity;
    }

    public double getDefaultMonthlyFeeEur() {
        return defaultMonthlyFeeEur;
    }

    public boolean isDefaultPublicDirectory() {
        return defaultPublicDirectory;
    }

    public String getOwnerPlanName() {
        return ownerPlanName;
    }

    public String getMemberPlanName() {
        return memberPlanName;
    }
}
