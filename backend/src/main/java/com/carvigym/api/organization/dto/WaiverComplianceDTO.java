package com.carvigym.api.organization.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;
import java.util.List;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class WaiverComplianceDTO {
    private Long organizationId;
    private Integer currentVersionNumber;
    private boolean requireWaiverForAccess;
    private long totalMembers;
    private long signedCurrentCount;
    private long pendingSignatureCount;
    private long medicalReviewCount;
    private long clearedCount;
    private double compliancePct;
    private List<MemberWaiverStatusDTO> members;

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class MemberWaiverStatusDTO {
        private Long userId;
        private String username;
        private String displayName;
        private String role;
        private String membershipStatus;
        private boolean signedCurrentVersion;
        private Integer signedVersionNumber;
        private boolean parqFlagged;
        private String clearanceStatus;
        private String emergencyContactName;
        private String emergencyContactPhone;
        private String emergencyContactRelation;
        private LocalDateTime acceptedAt;
    }
}
