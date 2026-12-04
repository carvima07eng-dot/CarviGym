package com.carvigym.api.organization.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class DepartmentChallengeStandingDTO {
    private int position;
    private String department;
    private int participants;
    private double totalScore;
    private double averageScorePerParticipant;
}
