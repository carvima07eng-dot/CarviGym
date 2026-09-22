package com.carvigym.api.ranking.controller;

import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.ranking.dto.LeaderboardDTO;
import com.carvigym.api.ranking.dto.UserRankDTO;
import com.carvigym.api.ranking.service.RankingService;
import com.carvigym.api.user.entity.User;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import java.util.Collections;
import java.util.List;

@RestController
@RequestMapping("/api/rankings")
@RequiredArgsConstructor
public class RankingController {

    private final RankingService rankingService;

    @GetMapping("/me")
    public ResponseEntity<List<UserRankDTO>> getMyRanks(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(rankingService.getMyRanks(user.getId()));
    }

    @GetMapping("/me/{muscleGroup}")
    public ResponseEntity<UserRankDTO> getMyRankForMuscleGroup(@AuthenticationPrincipal User user,
                                                                 @PathVariable MuscleGroup muscleGroup) {
        return ResponseEntity.ok(rankingService.getMyRankForMuscleGroup(user.getId(), muscleGroup));
    }

    @GetMapping("/leaderboard/{muscleGroup}")
    public ResponseEntity<List<LeaderboardDTO>> getLeaderboard(@PathVariable MuscleGroup muscleGroup) {
        return ResponseEntity.ok(rankingService.getLeaderboard(muscleGroup, 100));
    }

    @GetMapping("/leaderboard/{muscleGroup}/friends")
    public ResponseEntity<List<LeaderboardDTO>> getFriendsLeaderboard(
            @PathVariable MuscleGroup muscleGroup,
            @AuthenticationPrincipal User user) {
        return ResponseEntity.ok(rankingService.getFriendsLeaderboard(muscleGroup, Collections.emptyList(), user.getId()));
    }

    @GetMapping("/compare/{userId}")
    public ResponseEntity<List<UserRankDTO>> compareRanks(@AuthenticationPrincipal User user,
                                                            @PathVariable Long userId) {
        return ResponseEntity.ok(rankingService.compareRanks(user.getId(), userId));
    }
}
