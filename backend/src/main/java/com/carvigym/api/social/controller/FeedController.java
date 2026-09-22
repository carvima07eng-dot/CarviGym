package com.carvigym.api.social.controller;

import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.social.dto.PostDTO;
import com.carvigym.api.social.service.FeedService;
import com.carvigym.api.user.entity.User;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import java.util.Collections;

@RestController
@RequestMapping("/api/social")
@RequiredArgsConstructor
public class FeedController {

    private final FeedService feedService;

    @GetMapping("/feed")
    public ResponseEntity<PagedResponse<PostDTO>> getFeed(
            @AuthenticationPrincipal User user,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return ResponseEntity.ok(feedService.getFeed(user.getId(), page, size));
    }

    @GetMapping("/feed/friends")
    public ResponseEntity<PagedResponse<PostDTO>> getFriendsFeed(
            @AuthenticationPrincipal User user,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return ResponseEntity.ok(feedService.getFriendsFeed(user.getId(), Collections.emptyList(), page, size));
    }
}
