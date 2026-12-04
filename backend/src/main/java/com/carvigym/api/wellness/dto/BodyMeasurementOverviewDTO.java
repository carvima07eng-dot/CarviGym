package com.carvigym.api.wellness.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.util.List;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class BodyMeasurementOverviewDTO {
    private BodyMeasurementDTO latest;
    private BodyMeasurementDTO baseline;
    private BodyMeasurementDeltasDTO deltas;
    private Double bicepSymmetryPct;
    private Double thighSymmetryPct;
    private Double calfSymmetryPct;
    private List<BodyMeasurementDTO> history;
}
