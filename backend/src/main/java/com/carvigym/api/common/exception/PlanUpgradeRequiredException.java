package com.carvigym.api.common.exception;

import com.carvigym.api.organization.entity.OrganizationFeature;

public class PlanUpgradeRequiredException extends RuntimeException {

    private final String feature;
    private final String requiredTier;

    public PlanUpgradeRequiredException(OrganizationFeature feature) {
        super("Esta funcionalidad (" + feature.getLabel() + ") requiere el plan " + feature.getRequiredTier().name() + ".");
        this.feature = feature.name();
        this.requiredTier = feature.getRequiredTier().name();
    }

    public PlanUpgradeRequiredException(String feature, String requiredTier, String message) {
        super(message);
        this.feature = feature;
        this.requiredTier = requiredTier;
    }

    public String getFeature() {
        return feature;
    }

    public String getRequiredTier() {
        return requiredTier;
    }
}
