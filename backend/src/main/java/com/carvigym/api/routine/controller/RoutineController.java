package com.carvigym.api.routine.controller;

import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.routine.dto.RoutineCreateRequest;
import com.carvigym.api.routine.dto.RoutineDTO;
import com.carvigym.api.routine.service.RoutineService;
import com.carvigym.api.user.entity.User;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/routines")
@RequiredArgsConstructor
public class RoutineController {

    private final RoutineService routineService;

    @PostMapping
    public ResponseEntity<RoutineDTO> create(@Valid @RequestBody RoutineCreateRequest request,
                                               @AuthenticationPrincipal User user) {
        return ResponseEntity.status(HttpStatus.CREATED).body(routineService.createRoutine(request, user));
    }

    @GetMapping
    public ResponseEntity<PagedResponse<RoutineDTO>> getMyRoutines(
            @AuthenticationPrincipal User user,
            @RequestParam(defaultValue = "0") int page, @RequestParam(defaultValue = "20") int size) {
        return ResponseEntity.ok(routineService.getMyRoutines(user.getId(), page, size));
    }

    @GetMapping("/{id}")
    public ResponseEntity<RoutineDTO> getRoutine(@PathVariable Long id,
                                                 @AuthenticationPrincipal User user) {
        return ResponseEntity.ok(routineService.getRoutine(id, user));
    }

    @PutMapping("/{id}")
    public ResponseEntity<RoutineDTO> update(@PathVariable Long id,
                                               @Valid @RequestBody RoutineCreateRequest request,
                                               @AuthenticationPrincipal User user) {
        return ResponseEntity.ok(routineService.updateRoutine(id, request, user));
    }

    @DeleteMapping("/{id}")
    public ResponseEntity<Void> delete(@PathVariable Long id, @AuthenticationPrincipal User user) {
        routineService.deleteRoutine(id, user);
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/{id}/import")
    public ResponseEntity<RoutineDTO> importRoutine(@PathVariable Long id, @AuthenticationPrincipal User user) {
        return ResponseEntity.status(HttpStatus.CREATED).body(routineService.importRoutine(id, user));
    }

    @GetMapping("/public")
    public ResponseEntity<PagedResponse<RoutineDTO>> getPublic(
            @RequestParam(required = false) String search,
            @RequestParam(defaultValue = "0") int page, @RequestParam(defaultValue = "20") int size) {
        return ResponseEntity.ok(routineService.getPublicRoutines(search, page, size));
    }
}
