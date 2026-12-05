package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.*;
import lombok.Data;

@Data
public class UpdateRetentionPlaybookRequest {
    @NotBlank
    @Size(min = 2, max = 120)
    private String name;

    @Min(1)
    @Max(90)
    private Integer inactivityDays = 14;

    @Pattern(regexp = "^(CHAT_NUDGE|WINBACK_OFFER)$", message = "Canal inválido (CHAT_NUDGE o WINBACK_OFFER)")
    private String channel = "CHAT_NUDGE";

    @NotBlank
    @Size(min = 5, max = 600)
    private String messageTemplate;

    private Boolean active = true;
}
