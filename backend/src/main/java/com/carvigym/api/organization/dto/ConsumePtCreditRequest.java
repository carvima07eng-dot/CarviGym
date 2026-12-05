package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class ConsumePtCreditRequest {
    @Min(1)
    @Max(10)
    private Integer credits = 1;

    @Size(max = 300)
    private String reason;
}
