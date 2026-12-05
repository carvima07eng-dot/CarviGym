package com.carvigym.api.wellness.service;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.wellness.dto.AddMealRequest;
import com.carvigym.api.wellness.dto.CreateMealPresetRequest;
import com.carvigym.api.wellness.dto.MealPresetDTO;
import com.carvigym.api.wellness.dto.WellnessOverviewDTO;
import com.carvigym.api.wellness.entity.MealPreset;
import com.carvigym.api.wellness.entity.MealType;
import com.carvigym.api.wellness.repository.MealPresetRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;
import java.util.Set;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class MealPresetService {

    private record GlobalSeed(String name, MealType mealType, int calories, int proteinG, int carbsG, int fatG) {}

    private static final List<GlobalSeed> GLOBAL_PRESETS = List.of(
            new GlobalSeed("Batido proteína + plátano", MealType.SNACK, 310, 32, 38, 3),
            new GlobalSeed("Pollo + arroz + brócoli", MealType.LUNCH, 620, 52, 68, 12),
            new GlobalSeed("Yogur griego + avena + arándanos", MealType.BREAKFAST, 410, 28, 52, 9),
            new GlobalSeed("Tortilla 3 huevos + tostada integral", MealType.BREAKFAST, 430, 29, 28, 21),
            new GlobalSeed("Salmón + patata + aguacate", MealType.DINNER, 670, 44, 48, 32),
            new GlobalSeed("Atún + pasta integral", MealType.LUNCH, 560, 42, 70, 10)
    );

    private final MealPresetRepository presetRepository;
    private final WellnessService wellnessService;

    @EventListener(ApplicationReadyEvent.class)
    @Transactional
    public void seedGlobalPresets() {
        Set<String> existing = presetRepository.findByUserIsNull().stream()
                .map(MealPreset::getName)
                .collect(Collectors.toSet());
        LocalDateTime now = LocalDateTime.now();
        List<MealPreset> missing = GLOBAL_PRESETS.stream()
                .filter(s -> !existing.contains(s.name()))
                .map(s -> MealPreset.builder()
                        .user(null)
                        .name(s.name())
                        .mealType(s.mealType())
                        .calories(s.calories())
                        .proteinG(s.proteinG())
                        .carbsG(s.carbsG())
                        .fatG(s.fatG())
                        .useCount(0)
                        .createdAt(now)
                        .build())
                .toList();
        if (!missing.isEmpty()) {
            presetRepository.saveAll(missing);
        }
    }

    @Transactional(readOnly = true)
    public List<MealPresetDTO> listPresets(User user) {
        return presetRepository.findAvailableForUser(user.getId()).stream()
                .map(MealPresetService::toDTO)
                .toList();
    }

    @Transactional
    public MealPresetDTO createPreset(User user, CreateMealPresetRequest req) {
        if (presetRepository.countByUserId(user.getId()) >= 50) {
            throw new BadRequestException("Has alcanzado el límite de 50 plantillas personalizadas de comidas.");
        }
        MealPreset preset = MealPreset.builder()
                .user(user)
                .name(req.getName().trim())
                .mealType(req.getMealType() != null ? req.getMealType() : MealType.SNACK)
                .calories(req.getCalories())
                .proteinG(req.getProteinG() != null ? req.getProteinG() : 0)
                .carbsG(req.getCarbsG() != null ? req.getCarbsG() : 0)
                .fatG(req.getFatG() != null ? req.getFatG() : 0)
                .useCount(0)
                .createdAt(LocalDateTime.now())
                .build();
        preset = presetRepository.save(preset);
        return toDTO(preset);
    }

    @Transactional
    public void deletePreset(User user, Long presetId) {
        MealPreset preset = presetRepository.findByIdAndUserId(presetId, user.getId())
                .orElseThrow(() -> new ResourceNotFoundException("Plantilla de comida no encontrada o no modificable"));
        presetRepository.delete(preset);
    }

    @Transactional
    public WellnessOverviewDTO logPreset(User user, Long presetId, LocalDate date) {
        MealPreset preset = presetRepository.findAvailableByIdForUser(presetId, user.getId())
                .orElseThrow(() -> new ResourceNotFoundException("Plantilla de comida no encontrada"));
        presetRepository.incrementUseCount(preset.getId());

        AddMealRequest req = new AddMealRequest();
        req.setDate(date);
        req.setMealType(preset.getMealType());
        req.setName(preset.getName());
        req.setCalories(preset.getCalories());
        req.setProteinG(preset.getProteinG());
        req.setCarbsG(preset.getCarbsG());
        req.setFatG(preset.getFatG());
        return wellnessService.addMeal(user, req);
    }

    private static MealPresetDTO toDTO(MealPreset p) {
        return MealPresetDTO.builder()
                .id(p.getId())
                .name(p.getName())
                .mealType(p.getMealType())
                .calories(p.getCalories())
                .proteinG(p.getProteinG())
                .carbsG(p.getCarbsG())
                .fatG(p.getFatG())
                .useCount(p.getUseCount())
                .global(p.getUser() == null)
                .createdAt(p.getCreatedAt())
                .build();
    }
}
