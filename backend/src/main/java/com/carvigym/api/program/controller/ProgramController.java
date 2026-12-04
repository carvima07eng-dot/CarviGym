package com.carvigym.api.program.controller;

import com.carvigym.api.program.dto.CompleteProgramDayRequest;
import com.carvigym.api.program.dto.GenerateProgramRequest;
import com.carvigym.api.program.dto.TrainingProgramDTO;
import com.carvigym.api.program.service.ProgramService;
import com.carvigym.api.user.entity.User;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/programs")
@RequiredArgsConstructor
public class ProgramController {

    private final ProgramService programService;

    @PostMapping("/generate")
    public ResponseEntity<TrainingProgramDTO> generate(
            @AuthenticationPrincipal User user,
            @Valid @RequestBody GenerateProgramRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(programService.generateProgram(user, request));
    }

    @GetMapping
    public ResponseEntity<List<TrainingProgramDTO>> list(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(programService.listPrograms(user));
    }

    @GetMapping("/active")
    public ResponseEntity<TrainingProgramDTO> getActive(@AuthenticationPrincipal User user) {
        return programService.getActiveProgram(user)
                .map(ResponseEntity::ok)
                .orElseGet(() -> ResponseEntity.noContent().build());
    }

    @GetMapping("/{id}")
    public ResponseEntity<TrainingProgramDTO> getOne(
            @AuthenticationPrincipal User user,
            @PathVariable Long id) {
        return ResponseEntity.ok(programService.getProgram(user, id));
    }

    @PostMapping("/{id}/days/{dayId}/complete")
    public ResponseEntity<TrainingProgramDTO> completeDay(
            @AuthenticationPrincipal User user,
            @PathVariable Long id,
            @PathVariable Long dayId,
            @RequestBody(required = false) CompleteProgramDayRequest request) {
        return ResponseEntity.ok(programService.completeProgramDay(user, id, dayId, request));
    }

    @DeleteMapping("/{id}")
    public ResponseEntity<Void> delete(
            @AuthenticationPrincipal User user,
            @PathVariable Long id) {
        programService.deleteProgram(user, id);
        return ResponseEntity.noContent().build();
    }
}
