package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class CreateAnnouncementRequest {
    @NotBlank
    @Size(min = 2, max = 120)
    private String title;

    @NotBlank
    @Size(min = 2, max = 600)
    private String content;

    @Size(max = 24)
    private String category = "GENERAL";

    private Boolean pinned = false;
}
