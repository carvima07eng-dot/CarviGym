package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.NotNull;
import lombok.Data;

@Data
public class MarkAttendanceRequest {

    @NotNull
    private Long userId;

    @NotNull
    private Boolean attended;
}
