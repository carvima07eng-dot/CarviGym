package com.carvigym.api.social.controller;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.social.dto.PostCreateRequest;
import com.carvigym.api.social.dto.PostDTO;
import com.carvigym.api.social.entity.ReactionType;
import com.carvigym.api.social.service.PostService;
import com.carvigym.api.user.entity.User;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.multipart.MultipartFile;

import java.util.Locale;

@RestController
@RequestMapping("/api/social")
@RequiredArgsConstructor
public class PostController {

    private final PostService postService;

    @PostMapping(value = "/posts", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public ResponseEntity<PostDTO> createPost(
            @Valid @RequestPart("data") PostCreateRequest request,
            @RequestPart(value = "image", required = false) MultipartFile image,
            @AuthenticationPrincipal User user) {
        return ResponseEntity.status(HttpStatus.CREATED).body(postService.createPost(request, image, user));
    }

    @PostMapping("/posts/text")
    public ResponseEntity<PostDTO> createTextPost(
            @Valid @RequestBody PostCreateRequest request,
            @AuthenticationPrincipal User user) {
        return ResponseEntity.status(HttpStatus.CREATED).body(postService.createPost(request, null, user));
    }

    @GetMapping("/posts/{id}")
    public ResponseEntity<PostDTO> getPost(@PathVariable Long id, @AuthenticationPrincipal User user) {
        return ResponseEntity.ok(postService.getPost(id, user.getId()));
    }

    @DeleteMapping("/posts/{id}")
    public ResponseEntity<Void> deletePost(@PathVariable Long id, @AuthenticationPrincipal User user) {
        postService.deletePost(id, user);
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/posts/{id}/like")
    public ResponseEntity<Void> likePost(@PathVariable Long id, @AuthenticationPrincipal User user) {
        postService.likePost(id, user);
        return ResponseEntity.noContent().build();
    }

    @DeleteMapping("/posts/{id}/like")
    public ResponseEntity<Void> unlikePost(@PathVariable Long id, @AuthenticationPrincipal User user) {
        postService.unlikePost(id, user);
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/posts/{id}/react")
    public ResponseEntity<PostDTO> reactToPost(
            @PathVariable Long id,
            @RequestParam(defaultValue = "FIRE") String type,
            @AuthenticationPrincipal User user) {
        ReactionType reactionType;
        try {
            reactionType = ReactionType.valueOf(type.trim().toUpperCase(Locale.ROOT));
        } catch (IllegalArgumentException e) {
            throw new BadRequestException("Tipo de reacción no válido. Usa: FIRE, MUSCLE, CLAP, BOLT o HEART");
        }
        return ResponseEntity.ok(postService.reactToPost(id, reactionType, user));
    }
}
