package com.carvigym.api.boss.controller;

import com.carvigym.api.boss.dto.BossFightDTO;
import com.carvigym.api.boss.service.BossFightService;
import com.carvigym.api.user.entity.User;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@RestController
@RequestMapping("/api/boss")
@RequiredArgsConstructor
public class BossFightController {

    private final BossFightService bossFightService;

    @GetMapping("/current")
    public ResponseEntity<BossFightDTO> getCurrentBoss(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(bossFightService.getCurrentBoss(user.getId()));
    }

    @GetMapping("/history")
    public ResponseEntity<List<BossFightDTO>> getHistory(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(bossFightService.getHistory(user.getId()));
    }
}
