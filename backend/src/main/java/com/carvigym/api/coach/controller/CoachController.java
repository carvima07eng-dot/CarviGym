package com.carvigym.api.coach.controller;

import com.carvigym.api.coach.dto.CoachAskRequest;
import com.carvigym.api.coach.dto.CoachConversationDTO;
import com.carvigym.api.coach.dto.CoachKeyRequest;
import com.carvigym.api.coach.dto.CoachMessageDTO;
import com.carvigym.api.coach.dto.CoachRoutineRequest;
import com.carvigym.api.coach.dto.CoachStatusDTO;
import com.carvigym.api.coach.dto.SpotterChatRequest;
import com.carvigym.api.coach.dto.SpotterChatResponse;
import com.carvigym.api.coach.service.CoachService;
import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.routine.dto.RoutineDTO;
import com.carvigym.api.user.entity.User;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import java.net.InetAddress;
import java.net.UnknownHostException;
import java.util.List;

@RestController
@RequestMapping("/api/coach")
@RequiredArgsConstructor
public class CoachController {

    private static final List<String> PROXY_HEADERS = List.of(
            "X-Forwarded-For", "Forwarded", "X-Real-IP", "CF-Connecting-IP", "True-Client-IP"
    );

    private final CoachService coachService;

    @Value("${carvigym.coach.allow-local-key-write:false}")
    private boolean allowLocalKeyWrite;

    @GetMapping("/status")
    public ResponseEntity<CoachStatusDTO> getStatus() {
        return ResponseEntity.ok(coachService.status());
    }

    /**
     * Stores the AI key on the server's own disk ONLY when explicitly enabled in local desktop mode
     * and invoked directly from loopback without any reverse-proxy headers.
     */
    @PutMapping("/key")
    public ResponseEntity<CoachStatusDTO> saveKey(@Valid @RequestBody CoachKeyRequest request,
                                                  HttpServletRequest http) {
        if (!allowLocalKeyWrite || !isDirectLocalRequest(http)) {
            throw new ForbiddenException(
                    "La clave de IA solo se puede actualizar en modo local directamente desde el equipo servidor.");
        }
        coachService.saveKey(request.getKey());
        return ResponseEntity.ok(coachService.status());
    }

    private static boolean isDirectLocalRequest(HttpServletRequest http) {
        for (String header : PROXY_HEADERS) {
            if (http.getHeader(header) != null) {
                return false;
            }
        }
        try {
            return InetAddress.getByName(http.getRemoteAddr()).isLoopbackAddress();
        } catch (UnknownHostException e) {
            return false;
        }
    }

    @GetMapping("/conversations")
    public ResponseEntity<List<CoachConversationDTO>> getConversations(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(coachService.conversations(user.getId()));
    }

    @DeleteMapping("/conversations/{id}")
    public ResponseEntity<Void> deleteConversation(@AuthenticationPrincipal User user, @PathVariable Long id) {
        coachService.deleteConversation(user.getId(), id);
        return ResponseEntity.noContent().build();
    }

    @GetMapping("/messages")
    public ResponseEntity<List<CoachMessageDTO>> getMessages(@AuthenticationPrincipal User user,
                                                             @RequestParam(required = false) Long conversationId) {
        return ResponseEntity.ok(coachService.history(user.getId(), conversationId));
    }

    @PostMapping("/messages")
    public ResponseEntity<CoachMessageDTO> ask(@AuthenticationPrincipal User user,
                                               @Valid @RequestBody CoachAskRequest request) {
        return ResponseEntity.ok(coachService.ask(user, request.getContent(), request.getConversationId()));
    }

    @DeleteMapping("/messages")
    public ResponseEntity<Void> clear(@AuthenticationPrincipal User user) {
        coachService.clear(user.getId());
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/routine")
    public ResponseEntity<RoutineDTO> generateRoutine(@AuthenticationPrincipal User user,
                                                      @Valid @RequestBody CoachRoutineRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).body(coachService.generateRoutine(user, request.getGoal()));
    }

    @PostMapping("/spotter-chat")
    public ResponseEntity<SpotterChatResponse> spotterChat(@AuthenticationPrincipal User user,
                                                           @Valid @RequestBody SpotterChatRequest request) {
        return ResponseEntity.ok(coachService.spotterChat(user, request));
    }
}
