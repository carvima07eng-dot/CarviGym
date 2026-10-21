package com.carvigym.api.live.controller;

import com.carvigym.api.live.dto.LiveStatusDTO;
import com.carvigym.api.live.service.LiveWorkoutService;
import com.carvigym.api.user.entity.User;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/live")
@RequiredArgsConstructor
public class LiveWorkoutController {

    private final LiveWorkoutService liveWorkoutService;

    @GetMapping("/me")
    public ResponseEntity<LiveStatusDTO> getMyLiveStatus(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(liveWorkoutService.getLiveStatus(user.getId()));
    }

    @GetMapping("/{userId}")
    public ResponseEntity<LiveStatusDTO> getUserLiveStatus(@AuthenticationPrincipal User user,
                                                           @PathVariable Long userId) {
        return ResponseEntity.ok(liveWorkoutService.getLiveStatus(user.getId(), userId));
    }
}
