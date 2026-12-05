package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import lombok.Data;

import java.util.Map;

@Data
public class AcceptWaiverRequest {
    @NotBlank
    @Size(min = 2, max = 120)
    private String signedFullName;

    /** Map of PAR-Q+ question key (e.g. "q1".."q7") to boolean (true = risk condition present). */
    private Map<String, Boolean> parqAnswers;

    @Size(max = 100)
    private String emergencyContactName;

    @Size(max = 32)
    private String emergencyContactPhone;

    @Size(max = 40)
    private String emergencyContactRelation;
}
