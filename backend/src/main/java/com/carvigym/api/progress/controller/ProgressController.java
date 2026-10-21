package com.carvigym.api.progress.controller;

import com.carvigym.api.progress.dto.LeagueDTO;
import com.carvigym.api.progress.dto.ProgressDTO;
import com.carvigym.api.progress.service.ProgressService;
import com.carvigym.api.user.entity.User;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/progress")
@RequiredArgsConstructor
public class ProgressController {

    private final ProgressService progressService;

    @GetMapping("/me")
    public ResponseEntity<ProgressDTO> getMyProgress(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(progressService.getProgress(user.getId()));
    }

    @GetMapping("/league")
    public ResponseEntity<LeagueDTO> getMyLeague(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(progressService.getLeague(user.getId()));
    }
}
