package com.carvigym.api.coach.controller;

import com.carvigym.api.coach.dto.CoachAskRequest;
import com.carvigym.api.coach.dto.CoachMessageDTO;
import com.carvigym.api.coach.dto.CoachRoutineRequest;
import com.carvigym.api.coach.dto.CoachStatusDTO;
import com.carvigym.api.coach.service.CoachService;
import com.carvigym.api.routine.dto.RoutineDTO;
import com.carvigym.api.user.entity.User;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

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

    @GetMapping("/messages")
    public ResponseEntity<List<CoachMessageDTO>> getMessages(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(coachService.history(user.getId()));
    }

    @PostMapping("/messages")
    public ResponseEntity<CoachMessageDTO> ask(@AuthenticationPrincipal User user,
                                               @Valid @RequestBody CoachAskRequest request) {
        return ResponseEntity.ok(coachService.ask(user, request.getContent()));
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
