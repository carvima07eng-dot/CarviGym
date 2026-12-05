package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class AdjustPtCreditRequest {
    @NotNull
    @Min(-100)
    @Max(100)
    private Integer deltaCredits;

    @NotBlank
    @Size(min = 2, max = 300)
    private String reason;
}
