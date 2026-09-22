package com.carvigym.api.social.controller;

import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.social.dto.FollowDTO;
import com.carvigym.api.social.service.FollowService;
import com.carvigym.api.user.entity.User;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/social")
@RequiredArgsConstructor
public class FollowController {

    private final FollowService followService;

    @PostMapping("/follow/{userId}")
    public ResponseEntity<Void> follow(@PathVariable Long userId, @AuthenticationPrincipal User user) {
        followService.follow(user.getId(), userId);
        return ResponseEntity.noContent().build();
    }

    @DeleteMapping("/follow/{userId}")
    public ResponseEntity<Void> unfollow(@PathVariable Long userId, @AuthenticationPrincipal User user) {
        followService.unfollow(user.getId(), userId);
        return ResponseEntity.noContent().build();
    }

    @GetMapping("/{userId}/followers")
    public ResponseEntity<PagedResponse<FollowDTO>> getFollowers(
            @PathVariable Long userId,
            @AuthenticationPrincipal User user,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return ResponseEntity.ok(followService.getFollowers(userId, user.getId(), page, size));
    }

    @GetMapping("/{userId}/following")
    public ResponseEntity<PagedResponse<FollowDTO>> getFollowing(
            @PathVariable Long userId,
            @AuthenticationPrincipal User user,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return ResponseEntity.ok(followService.getFollowing(userId, user.getId(), page, size));
    }
}
