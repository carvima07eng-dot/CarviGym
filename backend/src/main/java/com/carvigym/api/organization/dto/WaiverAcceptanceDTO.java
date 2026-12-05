package com.carvigym.api.organization.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class WaiverAcceptanceDTO {
    private Long id;
    private Long organizationId;
    private Long userId;
    private String memberName;
    private Long waiverTemplateId;
    private Integer templateVersion;
    private String signedFullName;
    private String legalBodySha256;
    private boolean parqFlagged;
    private String clearanceStatus;
    private String emergencyContactName;
    private String emergencyContactPhone;
    private String emergencyContactRelation;
    private LocalDateTime acceptedAt;
}
