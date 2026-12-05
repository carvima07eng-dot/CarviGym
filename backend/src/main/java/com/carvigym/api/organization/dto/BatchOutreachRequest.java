package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.*;
import lombok.Data;

import java.util.List;

@Data
public class BatchOutreachRequest {
    @Size(max = 50)
    private List<Long> userIds;

    @Pattern(regexp = "^(FREE_PT_SESSION|DISCOUNT_20|EXTENSION_7D|GUEST_PASS|CUSTOM)$",
            message = "Tipo de oferta inválido")
    private String offerType = "FREE_PT_SESSION";

    @Size(max = 100)
    private String offerLabel;

    @NotBlank
    @Size(min = 4, max = 320)
    private String message;

    @Min(1)
    @Max(60)
    private Integer validDays = 14;
}
