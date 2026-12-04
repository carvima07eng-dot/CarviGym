package com.carvigym.api.organization.dto;

import com.carvigym.api.organization.entity.SubscriptionTier;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.util.List;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class SubscriptionPlanDTO {
    private SubscriptionTier tier;
    private String name;
    private String tagline;
    private double monthlyPriceEur;
    private double annualPriceEur;
    private int annualSavingsPct;
    private int maxMemberSeats;
    private int maxStaffSeats;
    private List<String> features;
    private List<String> featureLabels;
    private boolean recommended;
}
