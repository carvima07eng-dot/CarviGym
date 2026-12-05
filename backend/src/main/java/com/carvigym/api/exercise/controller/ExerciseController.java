package com.carvigym.api.exercise.controller;

import com.carvigym.api.exercise.dto.ExerciseCreateRequest;
import com.carvigym.api.exercise.dto.ExerciseDTO;
import com.carvigym.api.exercise.dto.ExerciseUpdateRequest;
import com.carvigym.api.exercise.entity.Difficulty;
import com.carvigym.api.exercise.entity.Equipment;
import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.exercise.service.ExerciseService;
import com.carvigym.api.user.entity.User;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.context.request.WebRequest;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.List;
import java.util.concurrent.TimeUnit;

@RestController
@RequestMapping("/api/exercises")
@RequiredArgsConstructor
public class ExerciseController {

    private static final CacheControl CATALOG_CACHE_CONTROL =
            CacheControl.maxAge(600, TimeUnit.SECONDS).cachePrivate();

    private final ExerciseService exerciseService;

    @GetMapping
    public ResponseEntity<List<ExerciseDTO>> getExercises(
            @RequestParam(required = false) String search,
            @RequestParam(required = false) MuscleGroup muscleGroup,
            @RequestParam(required = false) Equipment equipment,
            @RequestParam(required = false) Difficulty difficulty,
            @RequestParam(required = false, defaultValue = "false") Boolean favoritesOnly,
            @RequestParam(required = false, defaultValue = "false") Boolean onlyCustom,
            @AuthenticationPrincipal User user,
            WebRequest webRequest) {
        Long userId = user != null ? user.getId() : null;
        List<ExerciseDTO> exercises = exerciseService.getAllExercises(
                search, muscleGroup, equipment, difficulty, favoritesOnly, onlyCustom, userId);

        String etag = computeCatalogETag(userId, exercises);
        if (webRequest != null && webRequest.checkNotModified(etag)) {
            // ServletWebRequest.checkNotModified already sets the ETag header on the servlet response
            return ResponseEntity.status(HttpStatus.NOT_MODIFIED)
                    .cacheControl(CATALOG_CACHE_CONTROL)
                    .varyBy(HttpHeaders.AUTHORIZATION, HttpHeaders.ACCEPT_ENCODING)
                    .build();
        }
        return ResponseEntity.ok()
                .eTag(etag)
                .cacheControl(CATALOG_CACHE_CONTROL)
                .varyBy(HttpHeaders.AUTHORIZATION, HttpHeaders.ACCEPT_ENCODING)
                .body(exercises);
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

    @PutMapping("/{id}")
    public ResponseEntity<ExerciseDTO> updateExercise(@PathVariable Long id,
                                                      @Valid @RequestBody ExerciseUpdateRequest request,
                                                      @AuthenticationPrincipal User user) {
        return ResponseEntity.ok(exerciseService.updateExercise(id, request, user));
    }

    @DeleteMapping("/{id}")
    public ResponseEntity<Void> deleteExercise(@PathVariable Long id,
                                               @AuthenticationPrincipal User user) {
        exerciseService.deleteExercise(id, user);
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/{id}/favorite")
    public ResponseEntity<ExerciseDTO> addFavorite(@PathVariable Long id,
                                                   @AuthenticationPrincipal User user) {
        return ResponseEntity.ok(exerciseService.addFavorite(id, user));
    }

    @DeleteMapping("/{id}/favorite")
    public ResponseEntity<Void> removeFavorite(@PathVariable Long id,
                                               @AuthenticationPrincipal User user) {
        exerciseService.removeFavorite(id, user);
        return ResponseEntity.noContent().build();
    }

    private static String computeCatalogETag(Long userId, List<ExerciseDTO> exercises) {
        try {
            MessageDigest md = MessageDigest.getInstance("SHA-256");
            md.update((userId != null ? userId.toString() : "anon").getBytes(StandardCharsets.UTF_8));
            md.update((byte) '|');
            md.update(Integer.toString(exercises.size()).getBytes(StandardCharsets.UTF_8));
            for (ExerciseDTO e : exercises) {
                String row = "|" + e.getId()
                        + ":" + e.getName()
                        + ":" + e.getMuscleGroup()
                        + ":" + e.getCategory()
                        + ":" + e.getEquipment()
                        + ":" + e.getDifficulty()
                        + ":" + e.getMovementPattern()
                        + ":" + e.getDefaultRestSeconds()
                        + ":" + e.getDescription()
                        + ":" + e.getImageUrl()
                        + ":" + Boolean.TRUE.equals(e.getIsDefault())
                        + ":" + Boolean.TRUE.equals(e.getIsFavorite());
                md.update(row.getBytes(StandardCharsets.UTF_8));
            }
            byte[] digest = md.digest();
            return "\"ex-" + HexFormat.of().formatHex(digest, 0, 12) + "\"";
        } catch (NoSuchAlgorithmException ex) {
            throw new IllegalStateException("SHA-256 unavailable", ex);
        }
    }
}
