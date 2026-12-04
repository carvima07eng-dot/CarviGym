package com.carvigym.api.organization.dto;

import com.carvigym.api.organization.entity.SubscriptionTier;
import jakarta.validation.constraints.NotNull;
import lombok.Data;

@Data
public class StartTrialRequest {
    @NotNull
    private SubscriptionTier trialTier;
}
