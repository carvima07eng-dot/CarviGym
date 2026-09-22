package com.carvigym.api.stats.controller;

import com.carvigym.api.stats.dto.*;
import com.carvigym.api.stats.service.StatsService;
import com.carvigym.api.user.entity.User;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/stats")
@RequiredArgsConstructor
public class StatsController {

    private final StatsService statsService;

    @GetMapping("/progression/{exerciseId}")
    public ResponseEntity<List<ProgressionDataDTO>> getProgression(
            @AuthenticationPrincipal User user,
            @PathVariable Long exerciseId) {
        return ResponseEntity.ok(statsService.getProgression(user.getId(), exerciseId));
    }

    @GetMapping("/volume/weekly")
    public ResponseEntity<List<VolumeDataDTO>> getWeeklyVolume(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(statsService.getWeeklyVolume(user.getId()));
    }

    @GetMapping("/volume/muscle-distribution")
    public ResponseEntity<List<MuscleDistributionDTO>> getMuscleDistribution(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(statsService.getMuscleDistribution(user.getId()));
    }

    @GetMapping("/personal-records")
    public ResponseEntity<List<PersonalRecordDTO>> getPersonalRecords(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(statsService.getPersonalRecords(user.getId()));
    }

    @GetMapping("/compare/{userId}")
    public ResponseEntity<ComparisonDTO> compareWithUser(@AuthenticationPrincipal User user,
                                                           @PathVariable Long userId) {
        return ResponseEntity.ok(statsService.compareWithUser(user.getId(), userId));
    }
}
