package com.carvigym.api.wellness.controller;

import com.carvigym.api.user.entity.User;
import com.carvigym.api.wellness.dto.AddMealRequest;
import com.carvigym.api.wellness.dto.UpdateWellnessRequest;
import com.carvigym.api.wellness.dto.WellnessOverviewDTO;
import com.carvigym.api.wellness.service.WellnessService;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDate;

@RestController
@RequestMapping("/api/wellness")
@RequiredArgsConstructor
public class WellnessController {

    private final WellnessService wellnessService;

    @GetMapping("/today")
    public ResponseEntity<WellnessOverviewDTO> getOverview(
            @AuthenticationPrincipal User user,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date) {
        return ResponseEntity.ok(wellnessService.getOverview(user, date));
    }

    @PutMapping("/metrics")
    public ResponseEntity<WellnessOverviewDTO> updateMetrics(
            @AuthenticationPrincipal User user,
            @Valid @RequestBody UpdateWellnessRequest request) {
        return ResponseEntity.ok(wellnessService.updateMetrics(user, request));
    }

    @PostMapping("/meals")
    public ResponseEntity<WellnessOverviewDTO> addMeal(
            @AuthenticationPrincipal User user,
            @Valid @RequestBody AddMealRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).body(wellnessService.addMeal(user, request));
    }

    @DeleteMapping("/meals/{mealId}")
    public ResponseEntity<WellnessOverviewDTO> deleteMeal(
            @AuthenticationPrincipal User user,
            @PathVariable Long mealId) {
        return ResponseEntity.ok(wellnessService.deleteMeal(user, mealId));
    }
}
