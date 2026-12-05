package com.carvigym.api.workout.controller;

import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.workout.dto.*;
import com.carvigym.api.workout.service.WorkoutService;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/workouts")
@RequiredArgsConstructor
public class WorkoutController {

    private final WorkoutService workoutService;

    @PostMapping
    public ResponseEntity<WorkoutDTO> startWorkout(@AuthenticationPrincipal User user,
                                                   @Valid @RequestBody(required = false) WorkoutCreateRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).body(workoutService.startWorkout(user, request));
    }

    @PutMapping("/{id}/finish")
    public ResponseEntity<WorkoutDTO> finishWorkout(@PathVariable Long id,
                                                    @Valid @RequestBody(required = false) WorkoutFinishRequest request,
                                                    @AuthenticationPrincipal User user) {
        return ResponseEntity.ok(workoutService.finishWorkout(id, user, request != null ? request.getNotes() : null));
    }

    @PostMapping("/{id}/sets")
    public ResponseEntity<WorkoutSetDTO> addSet(@PathVariable Long id,
                                                @Valid @RequestBody WorkoutSetCreateRequest request,
                                                @AuthenticationPrincipal User user) {
        return ResponseEntity.status(HttpStatus.CREATED).body(workoutService.addSet(id, request, user));
    }

    @PutMapping("/{id}/sets/{setId}")
    public ResponseEntity<WorkoutSetDTO> updateSet(@PathVariable Long id,
                                                   @PathVariable Long setId,
                                                   @Valid @RequestBody WorkoutSetUpdateRequest request,
                                                   @AuthenticationPrincipal User user) {
        return ResponseEntity.ok(workoutService.updateSet(id, setId, request, user));
    }

    @DeleteMapping("/{id}")
    public ResponseEntity<Void> discardWorkout(@PathVariable Long id, @AuthenticationPrincipal User user) {
        workoutService.discardWorkout(id, user);
        return ResponseEntity.noContent().build();
    }

    @DeleteMapping("/{id}/sets/{setId}")
    public ResponseEntity<Void> deleteSet(@PathVariable Long id,
                                          @PathVariable Long setId,
                                          @AuthenticationPrincipal User user) {
        workoutService.deleteSet(id, setId, user);
        return ResponseEntity.noContent().build();
    }

    @GetMapping
    public ResponseEntity<PagedResponse<WorkoutSummaryDTO>> getHistory(
            @AuthenticationPrincipal User user,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return ResponseEntity.ok(workoutService.getWorkoutHistory(user.getId(), page, size));
    }

    @GetMapping("/exercises/history")
    public ResponseEntity<Map<Long, List<ExerciseSessionHistoryDTO>>> getBatchExerciseHistory(
            @AuthenticationPrincipal User user,
            @RequestParam List<Long> exerciseIds,
            @RequestParam(defaultValue = "3") int sessions) {
        return ResponseEntity.ok(workoutService.getBatchExerciseHistory(user.getId(), exerciseIds, sessions));
    }

    @GetMapping("/exercises/{exerciseId}/history")
    public ResponseEntity<List<ExerciseSessionHistoryDTO>> getExerciseHistory(
            @PathVariable Long exerciseId,
            @RequestParam(defaultValue = "3") int sessions,
            @AuthenticationPrincipal User user) {
        return ResponseEntity.ok(workoutService.getExerciseHistory(user.getId(), exerciseId, sessions));
    }

    @GetMapping("/{id}")
    public ResponseEntity<WorkoutDTO> getWorkout(@PathVariable Long id,
                                                 @AuthenticationPrincipal User user) {
        return ResponseEntity.ok(workoutService.getWorkout(id, user));
    }

    @GetMapping("/today")
    public ResponseEntity<WorkoutDTO> getTodayWorkout(@AuthenticationPrincipal User user) {
        WorkoutDTO workout = workoutService.getTodayWorkout(user);
        if (workout == null) {
            return ResponseEntity.noContent().build();
        }
        return ResponseEntity.ok(workout);
    }

    @GetMapping("/active")
    public ResponseEntity<WorkoutDTO> getActiveWorkout(@AuthenticationPrincipal User user) {
        return workoutService.getActiveWorkout(user)
                .map(ResponseEntity::ok)
                .orElseGet(() -> ResponseEntity.noContent().build());
    }
}
