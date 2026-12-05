package com.carvigym.api.coach.dto;

import lombok.AllArgsConstructor;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@AllArgsConstructor
@NoArgsConstructor
public class CoachStatusDTO {
    private boolean configured;
    private String provider;
    private String model;
    private boolean canWriteLocalKey;

    public CoachStatusDTO(boolean configured, String provider, String model) {
        this(configured, provider, model, false);
    }
}
