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
public class WaiverTemplateDTO {
    private Long id;
    private Long organizationId;
    private String title;
    private Integer versionNumber;
    private String legalBody;
    private String legalBodySha256;
    private boolean requireParq;
    private boolean requireEmergencyContact;
    private boolean requireWaiverForAccess;
    private boolean active;
    private List<ParqQuestionDTO> parqQuestions;
    private boolean mySignedCurrentVersion;
    private WaiverAcceptanceDTO myAcceptance;
    private LocalDateTime createdAt;
    private LocalDateTime updatedAt;

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class ParqQuestionDTO {
        private String id;
        private String text;
    }
}
