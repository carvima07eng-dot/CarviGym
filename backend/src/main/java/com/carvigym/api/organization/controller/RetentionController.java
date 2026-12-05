package com.carvigym.api.organization.controller;

import com.carvigym.api.organization.dto.*;
import com.carvigym.api.organization.service.RetentionService;
import com.carvigym.api.user.entity.User;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/organizations/{orgId}/retention")
@RequiredArgsConstructor
public class RetentionController {

    private final RetentionService retentionService;

    @GetMapping("/summary")
    public ResponseEntity<RetentionSummaryDTO> getSummary(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        return ResponseEntity.ok(retentionService.getSummary(user, orgId));
    }

    @PostMapping("/members/{userId}/offer")
    public ResponseEntity<RetentionInterventionDTO> sendOffer(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long userId,
            @Valid @RequestBody SendRetentionOfferRequest request,
            HttpServletRequest httpRequest) {
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(retentionService.sendWinBackOffer(user, orgId, userId, request, httpRequest.getRemoteAddr()));
    }

    @PostMapping("/batch-outreach")
    public ResponseEntity<RetentionSummaryDTO.BatchOutreachResultDTO> batchOutreach(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @Valid @RequestBody BatchOutreachRequest request,
            HttpServletRequest httpRequest) {
        return ResponseEntity.ok(retentionService.sendBatchOutreach(user, orgId, request, httpRequest.getRemoteAddr()));
    }

    @PostMapping("/offers/{offerCode}/redeem")
    public ResponseEntity<RetentionInterventionDTO> redeemOffer(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable String offerCode,
            HttpServletRequest httpRequest) {
        return ResponseEntity.ok(retentionService.redeemOffer(user, orgId, offerCode, httpRequest.getRemoteAddr()));
    }

    @GetMapping("/playbooks")
    public ResponseEntity<List<RetentionPlaybookDTO>> listPlaybooks(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        return ResponseEntity.ok(retentionService.listPlaybooks(user, orgId));
    }

    @GetMapping("/playbooks/{triggerType}")
    public ResponseEntity<RetentionPlaybookDTO> getPlaybook(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable String triggerType) {
        return ResponseEntity.ok(retentionService.getPlaybook(user, orgId, triggerType));
    }

    @PutMapping("/playbooks/{triggerType}")
    public ResponseEntity<RetentionPlaybookDTO> upsertPlaybook(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable String triggerType,
            @Valid @RequestBody UpdateRetentionPlaybookRequest request,
            HttpServletRequest httpRequest) {
        return ResponseEntity.ok(retentionService.upsertPlaybook(
                user, orgId, triggerType, request, httpRequest.getRemoteAddr()));
    }
}
