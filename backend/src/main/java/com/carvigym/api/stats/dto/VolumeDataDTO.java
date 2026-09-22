package com.carvigym.api.stats.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class VolumeDataDTO {
    private String weekLabel;
    private Double totalVolume;
}
