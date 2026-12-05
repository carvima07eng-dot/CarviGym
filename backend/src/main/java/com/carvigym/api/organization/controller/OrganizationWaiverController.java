package com.carvigym.api.organization.controller;

import com.carvigym.api.organization.dto.*;
import com.carvigym.api.organization.service.OrganizationWaiverService;
import com.carvigym.api.user.entity.User;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/organizations/{orgId}/waiver")
@RequiredArgsConstructor
public class OrganizationWaiverController {

    private final OrganizationWaiverService waiverService;

    @GetMapping("/current")
    public ResponseEntity<WaiverTemplateDTO> getCurrent(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        return ResponseEntity.ok(waiverService.getCurrentWaiver(user, orgId));
    }

    @PutMapping("/template")
    public ResponseEntity<WaiverTemplateDTO> updateTemplate(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @Valid @RequestBody UpdateWaiverTemplateRequest request,
            HttpServletRequest httpRequest) {
        return ResponseEntity.ok(waiverService.updateTemplate(user, orgId, request, httpRequest.getRemoteAddr()));
    }

    @PostMapping("/accept")
    public ResponseEntity<WaiverAcceptanceDTO> acceptWaiver(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @Valid @RequestBody AcceptWaiverRequest request,
            HttpServletRequest httpRequest) {
        return ResponseEntity.ok(waiverService.acceptWaiver(user, orgId, request, httpRequest.getRemoteAddr()));
    }

    @GetMapping("/compliance")
    public ResponseEntity<WaiverComplianceDTO> getCompliance(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        return ResponseEntity.ok(waiverService.getCompliance(user, orgId));
    }

    @PutMapping("/members/{userId}/clearance")
    public ResponseEntity<WaiverComplianceDTO.MemberWaiverStatusDTO> updateClearance(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long userId,
            @Valid @RequestBody UpdateClearanceRequest request,
            HttpServletRequest httpRequest) {
        return ResponseEntity.ok(waiverService.updateMemberClearance(
                user, orgId, userId, request, httpRequest.getRemoteAddr()));
    }
}
