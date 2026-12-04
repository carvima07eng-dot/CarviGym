package com.carvigym.api.gamification.controller;

import com.carvigym.api.gamification.dto.*;
import com.carvigym.api.gamification.service.BadgeService;
import com.carvigym.api.gamification.service.ChallengeService;
import com.carvigym.api.gamification.service.StreakService;
import com.carvigym.api.gamification.service.WeeklySummaryService;
import com.carvigym.api.user.entity.User;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/gamification")
@RequiredArgsConstructor
public class GamificationController {

    private final BadgeService badgeService;
    private final StreakService streakService;
    private final ChallengeService challengeService;
    private final WeeklySummaryService weeklySummaryService;

    @GetMapping("/badges")
    public ResponseEntity<List<BadgeDTO>> getAllBadges(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(badgeService.getAllBadges(user.getId()));
    }

    @GetMapping("/streak")
    public ResponseEntity<StreakDTO> getStreak(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(streakService.getStreak(user.getId()));
    }

    @GetMapping("/challenges")
    public ResponseEntity<List<ChallengeDTO>> getActiveChallenges(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(challengeService.getActiveChallenges(user.getId()));
    }

    @GetMapping("/challenges/{id}")
    public ResponseEntity<ChallengeDTO> getChallengeDetail(@PathVariable Long id,
                                                             @AuthenticationPrincipal User user) {
        return ResponseEntity.ok(challengeService.getChallengeDetail(id, user.getId()));
    }

    @GetMapping("/challenges/{id}/leaderboard")
    public ResponseEntity<List<ChallengeLeaderboardDTO>> getChallengeLeaderboard(
            @PathVariable Long id,
            @AuthenticationPrincipal User user) {
        return ResponseEntity.ok(challengeService.getChallengeLeaderboard(id, user.getId()));
    }

    @PostMapping("/challenges/{id}/join")
    public ResponseEntity<Void> joinChallenge(@PathVariable Long id,
                                                @AuthenticationPrincipal User user) {
        challengeService.joinChallenge(id, user);
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/challenges")
    public ResponseEntity<ChallengeDTO> createChallenge(@Valid @RequestBody ChallengeCreateRequest request,
                                                          @AuthenticationPrincipal User user) {
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(challengeService.createChallenge(request, user));
    }

    @GetMapping("/weekly-summary")
    public ResponseEntity<WeeklySummaryDTO> getWeeklySummary(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(weeklySummaryService.getWeeklySummary(user.getId()));
    }
}
