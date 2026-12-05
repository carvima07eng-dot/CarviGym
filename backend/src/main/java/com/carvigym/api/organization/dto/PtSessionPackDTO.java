package com.carvigym.api.organization.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDate;
import java.time.LocalDateTime;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class PtSessionPackDTO {
    private Long id;
    private Long organizationId;
    private Long userId;
    private String memberName;
    private Long coachUserId;
    private String coachName;
    private String packName;
    private Integer totalCredits;
    private Integer remainingCredits;
    private Integer consumedCredits;
    private Double priceEur;
    private Double pricePerSessionEur;
    private LocalDate expiresAt;
    private String status;
    private String notes;
    private LocalDateTime createdAt;
    private LocalDateTime updatedAt;
}
