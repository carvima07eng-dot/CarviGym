package com.carvigym.api.wellness.controller;

import com.carvigym.api.user.entity.User;
import com.carvigym.api.wellness.dto.*;
import com.carvigym.api.wellness.service.BodyMeasurementService;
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
    private final BodyMeasurementService bodyMeasurementService;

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

    @GetMapping("/measurements")
    public ResponseEntity<BodyMeasurementOverviewDTO> getMeasurements(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(bodyMeasurementService.getOverview(user));
    }

    @PostMapping("/measurements")
    public ResponseEntity<BodyMeasurementOverviewDTO> upsertMeasurement(
            @AuthenticationPrincipal User user,
            @Valid @RequestBody UpsertBodyMeasurementRequest request) {
        return ResponseEntity.ok(bodyMeasurementService.upsert(user, request));
    }

    @DeleteMapping("/measurements/{id}")
    public ResponseEntity<BodyMeasurementOverviewDTO> deleteMeasurement(
            @AuthenticationPrincipal User user,
            @PathVariable Long id) {
        return ResponseEntity.ok(bodyMeasurementService.delete(user, id));
    }
}
