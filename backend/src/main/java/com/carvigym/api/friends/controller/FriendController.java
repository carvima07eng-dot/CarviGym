package com.carvigym.api.friends.controller;

import com.carvigym.api.friends.dto.*;
import com.carvigym.api.friends.service.FriendService;
import com.carvigym.api.friends.service.ReminderService;
import com.carvigym.api.user.entity.User;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/friends")
@RequiredArgsConstructor
public class FriendController {

    private final FriendService friendService;
    private final ReminderService reminderService;

    @GetMapping
    public ResponseEntity<List<FriendDTO>> getFriends(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(friendService.getFriends(user.getId()));
    }

    @PostMapping("/request/{userId}")
    public ResponseEntity<Void> sendRequest(@PathVariable Long userId, @AuthenticationPrincipal User user) {
        friendService.sendFriendRequest(user.getId(), userId);
        return ResponseEntity.status(HttpStatus.CREATED).build();
    }

    @GetMapping("/requests")
    public ResponseEntity<List<FriendRequestDTO>> getPendingRequests(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(friendService.getPendingRequests(user.getId()));
    }

    @PostMapping("/requests/{requestId}/accept")
    public ResponseEntity<Void> acceptRequest(@PathVariable Long requestId, @AuthenticationPrincipal User user) {
        friendService.acceptRequest(requestId, user.getId());
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/requests/{requestId}/reject")
    public ResponseEntity<Void> rejectRequest(@PathVariable Long requestId, @AuthenticationPrincipal User user) {
        friendService.rejectRequest(requestId, user.getId());
        return ResponseEntity.noContent().build();
    }

    @DeleteMapping("/{userId}")
    public ResponseEntity<Void> removeFriend(@PathVariable Long userId, @AuthenticationPrincipal User user) {
        friendService.removeFriend(user.getId(), userId);
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/reminders")
    public ResponseEntity<ReminderDTO> sendReminder(@Valid @RequestBody ReminderCreateRequest request,
                                                      @AuthenticationPrincipal User user) {
        return ResponseEntity.status(HttpStatus.CREATED).body(reminderService.sendReminder(request, user));
    }

    @GetMapping("/reminders")
    public ResponseEntity<List<ReminderDTO>> getReminders(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(reminderService.getReminders(user.getId()));
    }

    @PutMapping("/reminders/{id}/read")
    public ResponseEntity<Void> markReminderRead(@PathVariable Long id, @AuthenticationPrincipal User user) {
        reminderService.markAsRead(id, user.getId());
        return ResponseEntity.noContent().build();
    }
}
