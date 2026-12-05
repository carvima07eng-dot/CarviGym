package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.Size;
import lombok.Data;

@Data
public class UpdateMyMembershipRequest {
    @Size(max = 80)
    private String department;

    private Boolean shareWellnessAggregate;

    private Boolean shareWellnessWithCoach;
}
