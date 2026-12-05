package com.carvigym.api.organization.controller;

import com.carvigym.api.organization.dto.*;
import com.carvigym.api.organization.service.PtPackService;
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
@RequestMapping("/api/organizations/{orgId}")
@RequiredArgsConstructor
public class PtPackController {

    private final PtPackService ptPackService;

    @PostMapping("/pt-packs")
    public ResponseEntity<PtSessionPackDTO> createPack(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @Valid @RequestBody CreatePtPackRequest request,
            HttpServletRequest httpRequest) {
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(ptPackService.createPack(user, orgId, request, httpRequest.getRemoteAddr()));
    }

    @GetMapping("/pt-packs")
    public ResponseEntity<List<PtSessionPackDTO>> listPacks(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @RequestParam(required = false) Long userId) {
        return ResponseEntity.ok(ptPackService.listPacks(user, orgId, userId));
    }

    @GetMapping("/pt-packs/my")
    public ResponseEntity<PtCreditTransactionDTO.MyPtPacksResponse> getMyPacks(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        return ResponseEntity.ok(ptPackService.getMyPacks(user, orgId));
    }

    @PostMapping("/pt-packs/{packId}/consume")
    public ResponseEntity<PtSessionPackDTO> consumeCredits(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long packId,
            @RequestBody(required = false) @Valid ConsumePtCreditRequest request,
            HttpServletRequest httpRequest) {
        return ResponseEntity.ok(ptPackService.consumeCredits(user, orgId, packId, request, httpRequest.getRemoteAddr()));
    }

    @PostMapping("/pt-packs/{packId}/adjust")
    public ResponseEntity<PtSessionPackDTO> adjustCredits(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long packId,
            @Valid @RequestBody AdjustPtCreditRequest request,
            HttpServletRequest httpRequest) {
        return ResponseEntity.ok(ptPackService.adjustCredits(user, orgId, packId, request, httpRequest.getRemoteAddr()));
    }

    @GetMapping("/pt-packs/revenue-forecast")
    public ResponseEntity<PtRevenueForecastDTO> getRevenueForecast(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        return ResponseEntity.ok(ptPackService.getRevenueForecast(user, orgId));
    }

    @GetMapping("/members/{userId}/check-in-analytics")
    public ResponseEntity<MemberCheckInAnalyticsDTO> getCheckInAnalytics(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long userId) {
        return ResponseEntity.ok(ptPackService.getMemberCheckInAnalytics(user, orgId, userId));
    }
}
