package com.carvigym.api.social.controller;

import com.carvigym.api.social.dto.BlockedUserDTO;
import com.carvigym.api.social.dto.ContentReportDTO;
import com.carvigym.api.social.dto.ContentReportRequest;
import com.carvigym.api.social.service.BlockService;
import com.carvigym.api.user.entity.User;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/safety")
@RequiredArgsConstructor
public class SafetyController {

    private final BlockService blockService;

    @PostMapping("/blocks/{userId}")
    public ResponseEntity<BlockedUserDTO> blockUser(
            @AuthenticationPrincipal User user,
            @PathVariable Long userId) {
        return ResponseEntity.status(HttpStatus.CREATED).body(blockService.blockUser(user, userId));
    }

    @DeleteMapping("/blocks/{userId}")
    public ResponseEntity<Void> unblockUser(
            @AuthenticationPrincipal User user,
            @PathVariable Long userId) {
        blockService.unblockUser(user.getId(), userId);
        return ResponseEntity.noContent().build();
    }

    @GetMapping("/blocks")
    public ResponseEntity<List<BlockedUserDTO>> listBlockedUsers(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(blockService.getBlockedUsers(user.getId()));
    }

    @PostMapping("/reports")
    public ResponseEntity<ContentReportDTO> createReport(
            @AuthenticationPrincipal User user,
            @Valid @RequestBody ContentReportRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).body(blockService.createReport(user, request));
    }
}
