package com.carvigym.api.wellness.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class BodyMeasurementDeltasDTO {
    private Double weightVsBaselineKg;
    private Double weightVsPreviousKg;
    private Double bodyFatVsBaselinePct;
    private Double bodyFatVsPreviousPct;
    private Double waistVsBaselineCm;
    private Double waistVsPreviousCm;
    private Double chestVsBaselineCm;
    private Double chestVsPreviousCm;
    private Double armsAvgVsBaselineCm;
    private Double armsAvgVsPreviousCm;
    private Double thighsAvgVsBaselineCm;
    private Double thighsAvgVsPreviousCm;
}
