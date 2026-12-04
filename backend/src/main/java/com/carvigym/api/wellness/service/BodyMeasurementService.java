package com.carvigym.api.wellness.service;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.wellness.dto.*;
import com.carvigym.api.wellness.entity.BodyMeasurement;
import com.carvigym.api.wellness.repository.BodyMeasurementRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionTemplate;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Optional;
import java.util.function.Function;

@Service
@RequiredArgsConstructor
public class BodyMeasurementService {

    private final BodyMeasurementRepository measurementRepository;
    private final WellnessService wellnessService;
    private final UserRepository userRepository;
    private final PlatformTransactionManager transactionManager;

    @Transactional(readOnly = true)
    public BodyMeasurementOverviewDTO getOverview(User user) {
        return buildOverview(user.getId());
    }

    @Transactional
    public BodyMeasurementOverviewDTO upsert(User user, UpsertBodyMeasurementRequest req) {
        LocalDate date = req.getMeasuredOn() != null ? req.getMeasuredOn() : LocalDate.now();
        validateDate(date);
        validateMetrics(req);

        Double syncedWeightKg = null;
        Optional<BodyMeasurement> existing = measurementRepository.findByUserIdAndMeasuredOnForUpdate(user.getId(), date);
        if (existing.isPresent()) {
            BodyMeasurement entity = existing.get();
            applyMetrics(entity, req);
            measurementRepository.saveAndFlush(entity);
            syncedWeightKg = entity.getWeightKg();
        } else {
            boolean insertedInNewTx = false;
            try {
                TransactionTemplate tx = new TransactionTemplate(transactionManager);
                tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
                tx.executeWithoutResult(status -> {
                    BodyMeasurement fresh = BodyMeasurement.builder()
                            .user(userRepository.getReferenceById(user.getId()))
                            .measuredOn(date)
                            .createdAt(LocalDateTime.now())
                            .build();
                    applyMetrics(fresh, req);
                    measurementRepository.saveAndFlush(fresh);
                });
                insertedInNewTx = true;
                syncedWeightKg = req.getWeightKg() != null ? round1(req.getWeightKg()) : null;
            } catch (DataIntegrityViolationException ignored) {
                // Either a concurrent request inserted this user/date row first, or the user exists only in an uncommitted outer tx.
            }

            if (!insertedInNewTx) {
                BodyMeasurement entity = measurementRepository.findByUserIdAndMeasuredOnForUpdate(user.getId(), date)
                        .orElseGet(() -> BodyMeasurement.builder()
                                .user(user)
                                .measuredOn(date)
                                .createdAt(LocalDateTime.now())
                                .build());
                applyMetrics(entity, req);
                measurementRepository.saveAndFlush(entity);
                syncedWeightKg = entity.getWeightKg();
            }
        }

        if (date.equals(LocalDate.now()) && syncedWeightKg != null) {
            wellnessService.syncTodayWeightFromMeasurement(user, syncedWeightKg);
        }

        return buildOverview(user.getId());
    }

    private static void applyMetrics(BodyMeasurement entity, UpsertBodyMeasurementRequest req) {
        if (req.getWeightKg() != null) entity.setWeightKg(round1(req.getWeightKg()));
        if (req.getBodyFatPct() != null) entity.setBodyFatPct(round1(req.getBodyFatPct()));
        if (req.getNeckCm() != null) entity.setNeckCm(round1(req.getNeckCm()));
        if (req.getShouldersCm() != null) entity.setShouldersCm(round1(req.getShouldersCm()));
        if (req.getChestCm() != null) entity.setChestCm(round1(req.getChestCm()));
        if (req.getWaistCm() != null) entity.setWaistCm(round1(req.getWaistCm()));
        if (req.getHipsCm() != null) entity.setHipsCm(round1(req.getHipsCm()));
        if (req.getLeftBicepCm() != null) entity.setLeftBicepCm(round1(req.getLeftBicepCm()));
        if (req.getRightBicepCm() != null) entity.setRightBicepCm(round1(req.getRightBicepCm()));
        if (req.getLeftThighCm() != null) entity.setLeftThighCm(round1(req.getLeftThighCm()));
        if (req.getRightThighCm() != null) entity.setRightThighCm(round1(req.getRightThighCm()));
        if (req.getLeftCalfCm() != null) entity.setLeftCalfCm(round1(req.getLeftCalfCm()));
        if (req.getRightCalfCm() != null) entity.setRightCalfCm(round1(req.getRightCalfCm()));
        if (req.getNotes() != null) {
            String trimmed = req.getNotes().trim();
            entity.setNotes(trimmed.isEmpty() ? null : trimmed);
        }
    }

    @Transactional
    public BodyMeasurementOverviewDTO delete(User user, Long measurementId) {
        BodyMeasurement entity = measurementRepository.findByIdAndUserId(measurementId, user.getId())
                .orElseThrow(() -> new ResourceNotFoundException("Medición corporal no encontrada."));
        measurementRepository.delete(entity);
        measurementRepository.flush();
        return buildOverview(user.getId());
    }

    // ------------------------------------------------------------------ Overview & Analytics

    private BodyMeasurementOverviewDTO buildOverview(Long userId) {
        List<BodyMeasurement> recentDesc = measurementRepository.findTop30ByUserIdOrderByMeasuredOnDesc(userId);
        if (recentDesc.isEmpty()) {
            return BodyMeasurementOverviewDTO.builder()
                    .latest(null)
                    .baseline(null)
                    .deltas(BodyMeasurementDeltasDTO.builder().build())
                    .bicepSymmetryPct(null)
                    .thighSymmetryPct(null)
                    .calfSymmetryPct(null)
                    .history(List.of())
                    .build();
        }

        BodyMeasurement latest = recentDesc.get(0);
        BodyMeasurement previous = recentDesc.size() > 1 ? recentDesc.get(1) : null;
        BodyMeasurement baseline = measurementRepository.findFirstByUserIdOrderByMeasuredOnAsc(userId)
                .orElse(recentDesc.get(recentDesc.size() - 1));

        List<BodyMeasurement> chronological = new ArrayList<>(recentDesc);
        Collections.reverse(chronological);

        BodyMeasurementDeltasDTO deltas = BodyMeasurementDeltasDTO.builder()
                .weightVsBaselineKg(diff(latest.getWeightKg(), baseline.getWeightKg()))
                .weightVsPreviousKg(previous != null ? diff(latest.getWeightKg(), previous.getWeightKg()) : null)
                .bodyFatVsBaselinePct(diff(latest.getBodyFatPct(), baseline.getBodyFatPct()))
                .bodyFatVsPreviousPct(previous != null ? diff(latest.getBodyFatPct(), previous.getBodyFatPct()) : null)
                .waistVsBaselineCm(diff(latest.getWaistCm(), baseline.getWaistCm()))
                .waistVsPreviousCm(previous != null ? diff(latest.getWaistCm(), previous.getWaistCm()) : null)
                .chestVsBaselineCm(diff(latest.getChestCm(), baseline.getChestCm()))
                .chestVsPreviousCm(previous != null ? diff(latest.getChestCm(), previous.getChestCm()) : null)
                .armsAvgVsBaselineCm(diff(pairAvg(latest.getLeftBicepCm(), latest.getRightBicepCm()),
                        pairAvg(baseline.getLeftBicepCm(), baseline.getRightBicepCm())))
                .armsAvgVsPreviousCm(previous != null
                        ? diff(pairAvg(latest.getLeftBicepCm(), latest.getRightBicepCm()),
                        pairAvg(previous.getLeftBicepCm(), previous.getRightBicepCm()))
                        : null)
                .thighsAvgVsBaselineCm(diff(pairAvg(latest.getLeftThighCm(), latest.getRightThighCm()),
                        pairAvg(baseline.getLeftThighCm(), baseline.getRightThighCm())))
                .thighsAvgVsPreviousCm(previous != null
                        ? diff(pairAvg(latest.getLeftThighCm(), latest.getRightThighCm()),
                        pairAvg(previous.getLeftThighCm(), previous.getRightThighCm()))
                        : null)
                .build();

        Double bicepSym = latestSymmetry(recentDesc, BodyMeasurement::getLeftBicepCm, BodyMeasurement::getRightBicepCm);
        Double thighSym = latestSymmetry(recentDesc, BodyMeasurement::getLeftThighCm, BodyMeasurement::getRightThighCm);
        Double calfSym = latestSymmetry(recentDesc, BodyMeasurement::getLeftCalfCm, BodyMeasurement::getRightCalfCm);

        return BodyMeasurementOverviewDTO.builder()
                .latest(toDTO(latest))
                .baseline(toDTO(baseline))
                .deltas(deltas)
                .bicepSymmetryPct(bicepSym)
                .thighSymmetryPct(thighSym)
                .calfSymmetryPct(calfSym)
                .history(chronological.stream().map(BodyMeasurementService::toDTO).toList())
                .build();
    }

    private static void validateDate(LocalDate date) {
        LocalDate today = LocalDate.now();
        if (date.isBefore(today.minusDays(365)) || date.isAfter(today.plusDays(1))) {
            throw new BadRequestException("Fecha fuera del rango permitido (últimos 365 días hasta mañana).");
        }
    }

    private static void validateMetrics(UpsertBodyMeasurementRequest req) {
        Double[] values = {
                req.getWeightKg(), req.getBodyFatPct(), req.getNeckCm(), req.getShouldersCm(),
                req.getChestCm(), req.getWaistCm(), req.getHipsCm(),
                req.getLeftBicepCm(), req.getRightBicepCm(),
                req.getLeftThighCm(), req.getRightThighCm(),
                req.getLeftCalfCm(), req.getRightCalfCm()
        };
        boolean anyValue = false;
        for (Double v : values) {
            if (v != null) {
                if (!Double.isFinite(v)) {
                    throw new BadRequestException("Todas las mediciones deben ser valores numéricos finitos.");
                }
                anyValue = true;
            }
        }
        if (!anyValue) {
            throw new BadRequestException("Introduce al menos una medición corporal.");
        }
    }

    private static Double latestSymmetry(List<BodyMeasurement> recentDesc,
                                         Function<BodyMeasurement, Double> leftFn,
                                         Function<BodyMeasurement, Double> rightFn) {
        for (BodyMeasurement m : recentDesc) {
            Double l = leftFn.apply(m);
            Double r = rightFn.apply(m);
            if (l != null && r != null && l > 0 && r > 0) {
                double min = Math.min(l, r);
                double max = Math.max(l, r);
                return round1((min / max) * 100.0);
            }
        }
        return null;
    }

    private static Double pairAvg(Double a, Double b) {
        if (a != null && b != null) return (a + b) / 2.0;
        if (a != null) return a;
        return b;
    }

    private static Double diff(Double current, Double reference) {
        if (current == null || reference == null) return null;
        return round1(current - reference);
    }

    private static double round1(double v) {
        return Math.round(v * 10.0) / 10.0;
    }

    private static BodyMeasurementDTO toDTO(BodyMeasurement m) {
        return BodyMeasurementDTO.builder()
                .id(m.getId())
                .measuredOn(m.getMeasuredOn())
                .weightKg(m.getWeightKg())
                .bodyFatPct(m.getBodyFatPct())
                .neckCm(m.getNeckCm())
                .shouldersCm(m.getShouldersCm())
                .chestCm(m.getChestCm())
                .waistCm(m.getWaistCm())
                .hipsCm(m.getHipsCm())
                .leftBicepCm(m.getLeftBicepCm())
                .rightBicepCm(m.getRightBicepCm())
                .leftThighCm(m.getLeftThighCm())
                .rightThighCm(m.getRightThighCm())
                .leftCalfCm(m.getLeftCalfCm())
                .rightCalfCm(m.getRightCalfCm())
                .notes(m.getNotes())
                .createdAt(m.getCreatedAt())
                .build();
    }
}
