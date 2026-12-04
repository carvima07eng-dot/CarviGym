package com.carvigym.api.stats.controller;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.stats.dto.*;
import com.carvigym.api.stats.service.RecoveryService;
import com.carvigym.api.stats.service.StatsService;
import com.carvigym.api.stats.service.WrappedService;
import com.carvigym.api.user.entity.User;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import java.time.YearMonth;
import java.util.List;

@RestController
@RequestMapping("/api/stats")
@RequiredArgsConstructor
public class StatsController {

    private final StatsService statsService;
    private final RecoveryService recoveryService;
    private final WrappedService wrappedService;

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

    @GetMapping("/recovery")
    public ResponseEntity<RecoveryDTO> getRecovery(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(recoveryService.getRecovery(user.getId()));
    }

    @PostMapping("/deload-shield")
    public ResponseEntity<BiomechanicsDTO> activateDeloadShield(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(recoveryService.activateDeloadShield(user.getId()));
    }

    /** Monthly recap; defaults to the current month. */
    @GetMapping("/wrapped")
    public ResponseEntity<WrappedDTO> getWrapped(@AuthenticationPrincipal User user,
                                                 @RequestParam(required = false) Integer year,
                                                 @RequestParam(required = false) Integer month) {
        if ((year == null) != (month == null)) {
            throw new BadRequestException("Indica tanto el año como el mes");
        }
        YearMonth period;
        if (year != null) {
            if (year < 2000 || year > 2100 || month < 1 || month > 12) {
                throw new BadRequestException("Periodo no válido");
            }
            period = YearMonth.of(year, month);
        } else {
            period = YearMonth.now();
        }
        return ResponseEntity.ok(wrappedService.getWrapped(user.getId(), period));
    }

    @GetMapping("/compare/{userId}")
    public ResponseEntity<ComparisonDTO> compareWithUser(@AuthenticationPrincipal User user,
                                                           @PathVariable Long userId) {
        return ResponseEntity.ok(statsService.compareWithUser(user.getId(), userId));
    }

    @GetMapping("/heatmap")
    public ResponseEntity<TrainingHeatmapDTO> getTrainingHeatmap(
            @AuthenticationPrincipal User user,
            @RequestParam(defaultValue = "16") int weeks) {
        return ResponseEntity.ok(statsService.getTrainingHeatmap(user.getId(), weeks));
    }

    @GetMapping("/strength-standards")
    public ResponseEntity<StrengthStandardsDTO> getStrengthStandards(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(statsService.getStrengthStandards(user.getId()));
    }
}
