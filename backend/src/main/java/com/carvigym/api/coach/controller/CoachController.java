package com.carvigym.api.coach.controller;

import com.carvigym.api.coach.dto.CoachAskRequest;
import com.carvigym.api.coach.dto.CoachConversationDTO;
import com.carvigym.api.coach.dto.CoachKeyRequest;
import com.carvigym.api.coach.dto.CoachMessageDTO;
import com.carvigym.api.coach.dto.CoachRoutineRequest;
import com.carvigym.api.coach.dto.CoachStatusDTO;
import com.carvigym.api.coach.service.CoachService;
import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.routine.dto.RoutineDTO;
import com.carvigym.api.user.entity.User;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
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

    private final CoachService coachService;

    @GetMapping("/status")
    public ResponseEntity<CoachStatusDTO> getStatus() {
        return ResponseEntity.ok(coachService.status());
    }

    /**
     * Stores the AI key on the server's own disk. Only the PC running the server may do it, so a
     * phone on the same network cannot replace the key.
     */
    @PutMapping("/key")
    public ResponseEntity<CoachStatusDTO> saveKey(@Valid @RequestBody CoachKeyRequest request,
                                                  HttpServletRequest http) throws UnknownHostException {
        if (!InetAddress.getByName(http.getRemoteAddr()).isLoopbackAddress()) {
            throw new ForbiddenException("La clave solo se puede guardar desde el PC del servidor. "
                    + "Si el servidor va en Docker, ponla en GROQ_API_KEY del archivo .env y reinícialo.");
        }
        coachService.saveKey(request.getKey());
        return ResponseEntity.ok(coachService.status());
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

    /** Messages of one saved chat; without conversationId, of the most recent one. */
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
}
