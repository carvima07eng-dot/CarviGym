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
}
