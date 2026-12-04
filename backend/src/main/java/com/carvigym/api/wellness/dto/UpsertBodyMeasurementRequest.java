package com.carvigym.api.wellness.dto;

import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Size;
import lombok.Data;

import java.time.LocalDate;

@Data
public class UpsertBodyMeasurementRequest {

    private LocalDate measuredOn;

    @DecimalMin("25.0")
    @DecimalMax("350.0")
    private Double weightKg;

    @DecimalMin("2.0")
    @DecimalMax("70.0")
    private Double bodyFatPct;

    @DecimalMin("20.0")
    @DecimalMax("80.0")
    private Double neckCm;

    @DecimalMin("60.0")
    @DecimalMax("200.0")
    private Double shouldersCm;

    @DecimalMin("50.0")
    @DecimalMax("200.0")
    private Double chestCm;

    @DecimalMin("40.0")
    @DecimalMax("200.0")
    private Double waistCm;

    @DecimalMin("50.0")
    @DecimalMax("200.0")
    private Double hipsCm;

    @DecimalMin("15.0")
    @DecimalMax("80.0")
    private Double leftBicepCm;

    @DecimalMin("15.0")
    @DecimalMax("80.0")
    private Double rightBicepCm;

    @DecimalMin("30.0")
    @DecimalMax("120.0")
    private Double leftThighCm;

    @DecimalMin("30.0")
    @DecimalMax("120.0")
    private Double rightThighCm;

    @DecimalMin("20.0")
    @DecimalMax("80.0")
    private Double leftCalfCm;

    @DecimalMin("20.0")
    @DecimalMax("80.0")
    private Double rightCalfCm;

    @Size(max = 300)
    private String notes;
}
