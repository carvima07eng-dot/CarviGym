package com.carvigym.api.organization.entity;

public enum OrganizationRole {
    OWNER,
    ADMIN,
    COACH,
    MEMBER;

    public boolean canManageOperations() {
        return this == OWNER || this == ADMIN || this == COACH;
    }

    public boolean canManageBillingAndSettings() {
        return this == OWNER || this == ADMIN;
    }
}
