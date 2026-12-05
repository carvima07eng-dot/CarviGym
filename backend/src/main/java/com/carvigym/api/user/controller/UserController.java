package com.carvigym.api.user.controller;

import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.user.dto.DeleteAccountRequest;
import com.carvigym.api.user.dto.UpdateProfileRequest;
import com.carvigym.api.user.dto.UserProfileDTO;
import com.carvigym.api.user.dto.UserSummaryDTO;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.service.UserGdprService;
import com.carvigym.api.user.service.UserService;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpHeaders;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.multipart.MultipartFile;

import java.util.Map;

@RestController
@RequestMapping("/api/users")
@RequiredArgsConstructor
public class UserController {

    private final UserService userService;
    private final UserGdprService userGdprService;

    @GetMapping("/me")
    public ResponseEntity<UserProfileDTO> getMyProfile(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(userService.getProfile(user.getId()));
    }

    @PutMapping("/me")
    public ResponseEntity<UserProfileDTO> updateProfile(@AuthenticationPrincipal User user,
                                                         @Valid @RequestBody UpdateProfileRequest request) {
        return ResponseEntity.ok(userService.updateProfile(user.getId(), request));
    }

    @PostMapping("/me/avatar")
    public ResponseEntity<UserProfileDTO> uploadAvatar(@AuthenticationPrincipal User user,
                                                        @RequestParam("file") MultipartFile file) {
        return ResponseEntity.ok(userService.updateAvatar(user.getId(), file));
    }

    @GetMapping("/me/export")
    public ResponseEntity<Map<String, Object>> exportMyData(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok()
                .cacheControl(CacheControl.noStore())
                .header(HttpHeaders.PRAGMA, "no-cache")
                .body(userGdprService.exportMyData(user.getId()));
    }

    @DeleteMapping("/me")
    public ResponseEntity<Void> deleteMyAccount(
            @AuthenticationPrincipal User user,
            @Valid @RequestBody DeleteAccountRequest request,
            @RequestHeader(value = HttpHeaders.AUTHORIZATION, required = false) String authHeader) {
        userGdprService.deleteMyAccount(user.getId(), request.getPassword(), authHeader);
        return ResponseEntity.noContent().build();
    }

    @GetMapping("/{userId}")
    public ResponseEntity<UserProfileDTO> getUserProfile(@PathVariable Long userId,
                                                         @AuthenticationPrincipal User viewer) {
        return ResponseEntity.ok(userService.getProfile(userId, viewer.getId()));
    }

    @GetMapping("/search")
    public ResponseEntity<PagedResponse<UserSummaryDTO>> searchUsers(
            @AuthenticationPrincipal User viewer,
            @RequestParam String q,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return ResponseEntity.ok(userService.searchUsers(q, page, size, viewer != null ? viewer.getId() : null));
    }
}
