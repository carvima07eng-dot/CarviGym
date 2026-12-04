package com.carvigym.api.chat.controller;

import com.carvigym.api.chat.dto.ChatMessageDTO;
import com.carvigym.api.chat.dto.ConversationDTO;
import com.carvigym.api.chat.service.ChatService;
import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.user.entity.User;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/chat")
@RequiredArgsConstructor
public class ChatController {

    private final ChatService chatService;

    @GetMapping("/conversations")
    public ResponseEntity<List<ConversationDTO>> getConversations(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(chatService.getConversations(user.getId()));
    }

    @GetMapping("/messages/{userId}")
    public ResponseEntity<PagedResponse<ChatMessageDTO>> getMessages(
            @AuthenticationPrincipal User user, @PathVariable Long userId,
            @RequestParam(defaultValue = "0") int page, @RequestParam(defaultValue = "50") int size) {
        return ResponseEntity.ok(chatService.getMessages(user.getId(), userId, page, size));
    }

    @PostMapping("/messages/{userId}")
    public ResponseEntity<ChatMessageDTO> sendMessage(@AuthenticationPrincipal User user,
            @PathVariable Long userId, @RequestBody(required = false) Map<String, String> body) {
        String content = body != null ? body.get("content") : null;
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(chatService.sendMessage(user.getId(), userId, content));
    }

    @PutMapping("/messages/{userId}/read")
    public ResponseEntity<Void> markAsRead(@AuthenticationPrincipal User user, @PathVariable Long userId) {
        chatService.markAsRead(userId, user.getId());
        return ResponseEntity.noContent().build();
    }
}
