package com.carvigym.api.organization.dto;

import lombok.Data;

@Data
public class AssignCoachRequest {
    /** Null unassigns the client's coach. */
    private Long coachUserId;
}
