package com.carvigym.api.organization.dto;

import jakarta.validation.constraints.NotNull;
import lombok.Data;

@Data
public class TransferOwnershipRequest {
    @NotNull
    private Long newOwnerUserId;
}
