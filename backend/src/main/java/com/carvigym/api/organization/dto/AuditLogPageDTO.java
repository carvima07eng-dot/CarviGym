package com.carvigym.api.organization.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.util.List;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class AuditLogPageDTO {
    private List<OrganizationAuditLogDTO> items;
    private int page;
    private int size;
    private long totalElements;
    private int totalPages;
    private int retentionDays;
}
