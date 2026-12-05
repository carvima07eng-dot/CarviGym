package com.carvigym.api.organization.service;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.organization.dto.AuditLogPageDTO;
import com.carvigym.api.organization.dto.OrganizationAuditLogDTO;
import com.carvigym.api.organization.entity.Organization;
import com.carvigym.api.organization.entity.OrganizationAuditLog;
import com.carvigym.api.organization.entity.OrganizationFeature;
import com.carvigym.api.organization.entity.OrganizationMember;
import com.carvigym.api.organization.entity.SubscriptionTier;
import com.carvigym.api.organization.repository.OrganizationAuditLogRepository;
import com.carvigym.api.user.entity.User;
import com.fasterxml.jackson.databind.ObjectMapper;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Locale;
import java.util.Map;

@Slf4j
@Service
@RequiredArgsConstructor
public class OrganizationAuditService {

    private static final int PRO_RETENTION_DAYS = 30;
    private static final int ENTERPRISE_RETENTION_DAYS = 365;
    private static final int MAX_EXPORT_ROWS = 5000;

    private final OrganizationAccessGuard accessGuard;
    private final OrganizationAuditLogRepository auditLogRepository;
    private final ObjectMapper objectMapper;

    public void record(Organization org, User actor, String action, String targetType, Long targetId,
                       String summary, Map<String, ?> metadata, String ipAddress) {
        if (org == null || action == null || action.isBlank()) {
            return;
        }
        String metaJson = null;
        if (metadata != null && !metadata.isEmpty()) {
            try {
                metaJson = OrganizationAccessGuard.clamp(objectMapper.writeValueAsString(metadata), 4000);
            } catch (Exception e) {
                log.debug("Could not serialize audit metadata for action {}: {}", action, e.getMessage());
            }
        }
        OrganizationAuditLog entry = OrganizationAuditLog.builder()
                .organization(org)
                .actor(actor)
                .action(OrganizationAccessGuard.clamp(action.trim().toUpperCase(Locale.ROOT), 64))
                .targetType(OrganizationAccessGuard.clamp(OrganizationAccessGuard.trimOrNull(targetType), 40))
                .targetId(targetId)
                .summary(OrganizationAccessGuard.clamp(
                        summary != null && !summary.isBlank() ? summary.trim() : action, 500))
                .metadataJson(metaJson)
                .ipAddress(OrganizationAccessGuard.clamp(OrganizationAccessGuard.trimOrNull(ipAddress), 64))
                .createdAt(LocalDateTime.now())
                .build();
        auditLogRepository.save(entry);
    }

    public void record(Organization org, User actor, String action, String targetType, Long targetId,
                       String summary, Map<String, ?> metadata) {
        record(org, actor, action, targetType, targetId, summary, metadata, null);
    }

    @Transactional(readOnly = true)
    public AuditLogPageDTO listLogs(User actor, Long orgId, String action, Long actorUserId,
                                    Integer days, int page, int size) {
        OrganizationMember admin = accessGuard.requireAdmin(orgId, actor.getId());
        Organization org = admin.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.STAFF_AUDIT_LOG);

        int maxRetention = retentionDaysFor(org);
        int effectiveDays = (days == null || days <= 0) ? maxRetention : Math.min(days, maxRetention);
        int safePage = Math.max(0, page);
        int safeSize = Math.max(1, Math.min(100, size));
        String normalizedAction = action != null && !action.isBlank()
                ? action.trim().toUpperCase(Locale.ROOT) : null;

        LocalDateTime since = LocalDateTime.now().minusDays(effectiveDays);
        PageRequest pageable = PageRequest.of(safePage, safeSize);
        Page<OrganizationAuditLog> result;
        if (normalizedAction != null && actorUserId != null) {
            result = auditLogRepository.findRecentByOrgAndActionAndActor(orgId, since, normalizedAction, actorUserId, pageable);
        } else if (normalizedAction != null) {
            result = auditLogRepository.findRecentByOrgAndAction(orgId, since, normalizedAction, pageable);
        } else if (actorUserId != null) {
            result = auditLogRepository.findRecentByOrgAndActor(orgId, since, actorUserId, pageable);
        } else {
            result = auditLogRepository.findRecentByOrg(orgId, since, pageable);
        }

        return AuditLogPageDTO.builder()
                .items(result.getContent().stream().map(OrganizationAuditService::toDTO).toList())
                .page(result.getNumber())
                .size(result.getSize())
                .totalElements(result.getTotalElements())
                .totalPages(result.getTotalPages())
                .retentionDays(maxRetention)
                .build();
    }

    @Transactional
    public ExportResult exportLogs(User actor, Long orgId, String format, String action,
                                   Integer days, String ipAddress) {
        OrganizationMember admin = accessGuard.requireAdmin(orgId, actor.getId());
        Organization org = admin.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.COMPLIANCE_AUDIT_EXPORT);

        String fmt = format != null ? format.trim().toLowerCase(Locale.ROOT) : "csv";
        if (!"csv".equals(fmt) && !"json".equals(fmt)) {
            throw new BadRequestException("Formato no soportado. Usa csv o json.");
        }

        int maxRetention = retentionDaysFor(org);
        int effectiveDays = (days == null || days <= 0) ? maxRetention : Math.min(days, maxRetention);
        String normalizedAction = action != null && !action.isBlank()
                ? action.trim().toUpperCase(Locale.ROOT) : null;

        // Self-audit the compliance export before reading so the export itself is captured in the trail
        record(org, actor, "AUDIT_LOG_EXPORTED", "ORGANIZATION", orgId,
                "Exportación de registro de auditoría (" + fmt.toUpperCase(Locale.ROOT) + ", últimos " + effectiveDays + " días)",
                Map.of("format", fmt, "days", effectiveDays, "actionFilter", normalizedAction != null ? normalizedAction : "ALL"),
                ipAddress);

        LocalDateTime since = LocalDateTime.now().minusDays(effectiveDays);
        List<OrganizationAuditLog> rawExport = normalizedAction != null
                ? auditLogRepository.findExportByOrgAndAction(orgId, since, normalizedAction, PageRequest.of(0, MAX_EXPORT_ROWS))
                : auditLogRepository.findExportByOrg(orgId, since, PageRequest.of(0, MAX_EXPORT_ROWS));
        List<OrganizationAuditLogDTO> items = rawExport.stream()
                .map(OrganizationAuditService::toDTO)
                .toList();

        String safeSlug = OrganizationAccessGuard.sanitizeFilename(org.getSlug(), "org-" + orgId);
        if ("json".equals(fmt)) {
            return new ExportResult("carvigym-audit-" + safeSlug + ".json", "json", null, items);
        }

        StringBuilder csv = new StringBuilder("\uFEFF");
        csv.append("ID,Fecha_Hora,Accion,Actor_ID,Actor_Nombre,Tipo_Objetivo,Objetivo_ID,Resumen,IP,Metadatos\n");
        for (OrganizationAuditLogDTO item : items) {
            csv.append(String.join(",",
                    OrganizationAccessGuard.csvCell(item.getId()),
                    OrganizationAccessGuard.csvCell(item.getCreatedAt()),
                    OrganizationAccessGuard.csvCell(item.getAction()),
                    OrganizationAccessGuard.csvCell(item.getActorUserId()),
                    OrganizationAccessGuard.csvCell(item.getActorName()),
                    OrganizationAccessGuard.csvCell(item.getTargetType()),
                    OrganizationAccessGuard.csvCell(item.getTargetId()),
                    OrganizationAccessGuard.csvCell(item.getSummary()),
                    OrganizationAccessGuard.csvCell(item.getIpAddress()),
                    OrganizationAccessGuard.csvCell(item.getMetadataJson())
            )).append('\n');
        }
        return new ExportResult("carvigym-audit-" + safeSlug + ".csv", "csv", csv.toString(), null);
    }

    public record ExportResult(String filename, String format, String csvContent, List<OrganizationAuditLogDTO> jsonItems) {}

    private static int retentionDaysFor(Organization org) {
        return org.effectiveSubscriptionTier() == SubscriptionTier.ENTERPRISE
                ? ENTERPRISE_RETENTION_DAYS : PRO_RETENTION_DAYS;
    }

    public static OrganizationAuditLogDTO toDTO(OrganizationAuditLog l) {
        return OrganizationAuditLogDTO.builder()
                .id(l.getId())
                .organizationId(l.getOrganization().getId())
                .actorUserId(l.getActor() != null ? l.getActor().getId() : null)
                .actorName(l.getActor() != null ? OrganizationAccessGuard.displayName(l.getActor()) : "Sistema")
                .actorUsername(l.getActor() != null ? l.getActor().getUsername() : "system")
                .action(l.getAction())
                .targetType(l.getTargetType())
                .targetId(l.getTargetId())
                .summary(l.getSummary())
                .metadataJson(l.getMetadataJson())
                .ipAddress(l.getIpAddress())
                .createdAt(l.getCreatedAt())
                .build();
    }
}
