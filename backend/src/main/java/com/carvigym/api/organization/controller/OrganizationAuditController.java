package com.carvigym.api.organization.controller;

import com.carvigym.api.organization.dto.AuditLogPageDTO;
import com.carvigym.api.organization.service.OrganizationAuditService;
import com.carvigym.api.user.entity.User;
import jakarta.servlet.http.HttpServletRequest;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import java.nio.charset.StandardCharsets;

@RestController
@RequestMapping("/api/organizations/{orgId}/audit-logs")
@RequiredArgsConstructor
public class OrganizationAuditController {

    private final OrganizationAuditService auditService;

    @GetMapping
    public ResponseEntity<AuditLogPageDTO> listLogs(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @RequestParam(required = false) String action,
            @RequestParam(required = false) Long actorUserId,
            @RequestParam(required = false) Integer days,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "25") int size) {
        return ResponseEntity.ok(auditService.listLogs(user, orgId, action, actorUserId, days, page, size));
    }

    @GetMapping("/export")
    public ResponseEntity<?> exportLogs(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @RequestParam(defaultValue = "csv") String format,
            @RequestParam(required = false) String action,
            @RequestParam(required = false) Integer days,
            HttpServletRequest request) {
        OrganizationAuditService.ExportResult result = auditService.exportLogs(
                user, orgId, format, action, days, request.getRemoteAddr());
        if ("json".equals(result.format())) {
            return ResponseEntity.ok()
                    .header(HttpHeaders.CACHE_CONTROL, "no-store")
                    .header("X-Content-Type-Options", "nosniff")
                    .header("Referrer-Policy", "no-referrer")
                    .contentType(MediaType.APPLICATION_JSON)
                    .body(result.jsonItems());
        }
        return ResponseEntity.ok()
                .header(HttpHeaders.CONTENT_DISPOSITION, "attachment; filename=\"" + result.filename() + "\"")
                .header(HttpHeaders.CACHE_CONTROL, "no-store")
                .header("X-Content-Type-Options", "nosniff")
                .header("Referrer-Policy", "no-referrer")
                .contentType(new MediaType("text", "csv", StandardCharsets.UTF_8))
                .body(result.csvContent().getBytes(StandardCharsets.UTF_8));
    }
}
