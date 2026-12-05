package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.*;
import lombok.Data;

import java.time.LocalDate;

@Data
public class CreatePtPackRequest {
    @NotNull
    private Long userId;

    private Long coachUserId;

    @NotBlank
    @Size(min = 2, max = 120)
    private String packName;

    @NotNull
    @Min(1)
    @Max(200)
    private Integer totalCredits;

    @NotNull
    @DecimalMin("0.0")
    @DecimalMax("50000.0")
    private Double priceEur;

    private LocalDate expiresAt;

    @Size(max = 400)
    private String notes;
}
