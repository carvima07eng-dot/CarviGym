package com.carvigym.api.exercise.controller;

import com.carvigym.api.exercise.dto.ExerciseCreateRequest;
import com.carvigym.api.exercise.dto.ExerciseDTO;
import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.exercise.service.ExerciseService;
import com.carvigym.api.user.entity.User;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/exercises")
@RequiredArgsConstructor
public class ExerciseController {

    private final ExerciseService exerciseService;

    @GetMapping
    public ResponseEntity<List<ExerciseDTO>> getExercises(
            @RequestParam(required = false) String search,
            @RequestParam(required = false) MuscleGroup muscleGroup,
            @AuthenticationPrincipal User user) {
        Long userId = user != null ? user.getId() : 0L;
        return ResponseEntity.ok(exerciseService.getAllExercises(search, muscleGroup, userId));
    }

    @GetMapping("/{id}")
    public ResponseEntity<ExerciseDTO> getExercise(@PathVariable Long id,
                                                   @AuthenticationPrincipal User user) {
        Long userId = user != null ? user.getId() : null;
        return ResponseEntity.ok(exerciseService.getExercise(id, userId));
    }

    @PostMapping
    public ResponseEntity<ExerciseDTO> createExercise(@Valid @RequestBody ExerciseCreateRequest request,
                                                       @AuthenticationPrincipal User user) {
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(exerciseService.createExercise(request, user));
    }
}
