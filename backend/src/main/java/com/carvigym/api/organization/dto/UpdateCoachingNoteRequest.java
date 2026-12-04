package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class UpdateCoachingNoteRequest {
    @Pattern(regexp = "^(GENERAL|TECHNIQUE|NUTRITION|INJURY|CHECKIN|GOAL)$",
            message = "Categoría de nota inválida")
    private String category;

    @Pattern(regexp = "^(STAFF_ONLY|SHARED_WITH_CLIENT)$",
            message = "Visibilidad de nota inválida")
    private String visibility;

    @Size(min = 2, max = 1000)
    private String content;

    private Boolean pinned;
}
