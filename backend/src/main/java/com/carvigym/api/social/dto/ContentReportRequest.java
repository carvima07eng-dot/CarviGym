package com.carvigym.api.social.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class ContentReportRequest {

    @NotBlank(message = "El tipo de contenido es obligatorio")
    @Size(max = 20)
    private String targetType;

    @NotNull(message = "El identificador del objetivo es obligatorio")
    private Long targetId;

    @NotBlank(message = "El motivo del reporte es obligatorio")
    @Size(min = 2, max = 64)
    @Pattern(regexp = "(?i)(SPAM|HARASSMENT|INAPPROPRIATE|HATE_SPEECH|MISINFORMATION|OTHER)",
            message = "El motivo del reporte no es válido")
    private String reason;

    @Size(max = 500)
    private String details;
}
