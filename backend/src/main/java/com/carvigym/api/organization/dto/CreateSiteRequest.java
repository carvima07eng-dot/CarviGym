package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.*;
import lombok.Data;

@Data
public class CreateSiteRequest {
    @NotBlank
    @Size(min = 2, max = 120)
    private String name;

    @NotBlank
    @Size(min = 2, max = 80)
    private String siteLabel;

    @Size(max = 80)
    private String city;

    @Size(max = 200)
    private String address;

    @Min(5)
    @Max(2000)
    private Integer maxCapacity;

    @Size(max = 500)
    private String description;
}
