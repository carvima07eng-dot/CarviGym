package com.carvigym.api.wellness.service;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.organization.entity.OrganizationMember;
import com.carvigym.api.organization.repository.OrganizationMemberRepository;
import com.carvigym.api.progress.repository.XpEventRepository;
import com.carvigym.api.progress.service.ProgressService;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.wellness.dto.*;
import com.carvigym.api.wellness.entity.DailyWellnessLog;
import com.carvigym.api.wellness.entity.NutritionEntry;
import com.carvigym.api.wellness.repository.DailyWellnessLogRepository;
import com.carvigym.api.wellness.repository.NutritionEntryRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionTemplate;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;
import java.util.Optional;

@Service
@RequiredArgsConstructor
public class WellnessService {

    public static final int XP_CHECKIN = 15;
    public static final int XP_HYDRATION = 20;
    public static final int XP_PROTEIN = 25;
    public static final int MAX_DAILY_WELLNESS_XP = 60;

    static final String TAG_CHECKIN = "[Bienestar:Check-in]";
    static final String TAG_HYDRATION = "[Bienestar:Hidratación]";
    static final String TAG_PROTEIN = "[Bienestar:Proteína]";

    private final DailyWellnessLogRepository logRepository;
    private final NutritionEntryRepository nutritionEntryRepository;
    private final OrganizationMemberRepository organizationMemberRepository;
    private final XpEventRepository xpEventRepository;
    private final ProgressService progressService;
    private final UserRepository userRepository;
    private final PlatformTransactionManager transactionManager;

    @Transactional(readOnly = true)
    public WellnessOverviewDTO getOverview(User user, LocalDate requestedDate) {
        LocalDate date = requestedDate != null ? requestedDate : LocalDate.now();
        DailyWellnessLog log = logRepository.findByUserIdAndLogDate(user.getId(), date)
                .orElseGet(() -> buildDefaultLog(user, date));
        List<NutritionEntry> meals = nutritionEntryRepository.findByUserIdAndLogDateOrderByCreatedAtAsc(user.getId(), date);
        List<DailyWellnessLog> recent = logRepository.findByUserIdAndLogDateBetweenOrderByLogDateAsc(
                user.getId(), date.minusDays(6), date);

        int xpToday = date.equals(LocalDate.now()) ? computeWellnessXpEarnedToday(user.getId()) : 0;
        DailyWellnessDTO todayDto = toDTO(log, xpToday);
        return WellnessOverviewDTO.builder()
                .today(todayDto)
                .meals(meals.stream().map(WellnessService::toMealDTO).toList())
                .recentDays(recent.stream().map(WellnessService::toDTO).toList())
                .coachInsight(buildCoachInsight(todayDto))
                .build();
    }

    @Transactional
    public WellnessOverviewDTO updateMetrics(User user, UpdateWellnessRequest req) {
        LocalDate date = req.getDate() != null ? req.getDate() : LocalDate.now();
        validateWriteDate(date);
        DailyWellnessLog log = getOrCreateLog(user, date);

        boolean explicitMacroOverride = req.getCaloriesTarget() != null
                || req.getProteinTargetG() != null
                || req.getCarbsTargetG() != null
                || req.getFatTargetG() != null
                || req.getWaterTargetMl() != null;

        if (req.getWaterMl() != null) {
            log.setWaterMl(Math.max(0, req.getWaterMl()));
        } else if (req.getAddWaterMl() != null) {
            log.setWaterMl(Math.max(0, Math.min(12000, log.getWaterMl() + req.getAddWaterMl())));
        }
        if (req.getWaterTargetMl() != null) log.setWaterTargetMl(req.getWaterTargetMl());
        if (req.getCaloriesTarget() != null) log.setCaloriesTarget(req.getCaloriesTarget());
        if (req.getProteinTargetG() != null) log.setProteinTargetG(req.getProteinTargetG());
        if (req.getCarbsTargetG() != null) log.setCarbsTargetG(req.getCarbsTargetG());
        if (req.getFatTargetG() != null) log.setFatTargetG(req.getFatTargetG());

        boolean wellbeingInputProvided = false;
        if (req.getSleepHours() != null) {
            log.setSleepHours(req.getSleepHours());
            wellbeingInputProvided = true;
        }
        if (req.getEnergyLevel() != null) {
            log.setEnergyLevel(req.getEnergyLevel());
            wellbeingInputProvided = true;
        }
        if (req.getStressLevel() != null) {
            log.setStressLevel(req.getStressLevel());
            wellbeingInputProvided = true;
        }
        if (req.getSorenessLevel() != null) {
            log.setSorenessLevel(req.getSorenessLevel());
            wellbeingInputProvided = true;
        }
        if (wellbeingInputProvided) {
            log.setWellbeingCheckInLogged(true);
        }

        if (req.getBodyWeightKg() != null) {
            Double previousWeight = log.getBodyWeightKg();
            log.setBodyWeightKg(req.getBodyWeightKg());
            if (!explicitMacroOverride && (previousWeight == null || Math.abs(previousWeight - req.getBodyWeightKg()) >= 0.05)) {
                applyRecommendedTargetsPreservingCoachOverrides(user, log, req.getBodyWeightKg());
            }
        }
        if (req.getSteps() != null) log.setSteps(req.getSteps());
        if (req.getNotes() != null) {
            String trimmed = req.getNotes().trim();
            log.setNotes(trimmed.isEmpty() ? null : trimmed);
        }
        log.setUpdatedAt(LocalDateTime.now());
        logRepository.save(log);

        awardDailyWellnessXpIfEligible(user.getId(), log);
        return getOverview(user, date);
    }

    @Transactional
    public WellnessOverviewDTO addMeal(User user, AddMealRequest req) {
        LocalDate date = req.getDate() != null ? req.getDate() : LocalDate.now();
        validateWriteDate(date);
        DailyWellnessLog log = getOrCreateLog(user, date);

        NutritionEntry entry = NutritionEntry.builder()
                .user(user)
                .logDate(date)
                .mealType(req.getMealType())
                .name(req.getName().trim())
                .calories(req.getCalories())
                .proteinG(req.getProteinG() != null ? req.getProteinG() : 0)
                .carbsG(req.getCarbsG() != null ? req.getCarbsG() : 0)
                .fatG(req.getFatG() != null ? req.getFatG() : 0)
                .createdAt(LocalDateTime.now())
                .build();
        nutritionEntryRepository.save(entry);
        recalculateNutritionTotals(log, user.getId(), date);
        awardDailyWellnessXpIfEligible(user.getId(), log);
        return getOverview(user, date);
    }

    @Transactional
    public WellnessOverviewDTO deleteMeal(User user, Long mealId) {
        NutritionEntry entry = nutritionEntryRepository.findByIdAndUserId(mealId, user.getId())
                .orElseThrow(() -> new ResourceNotFoundException("Comida no encontrada"));
        LocalDate date = entry.getLogDate();
        validateWriteDate(date);
        nutritionEntryRepository.delete(entry);
        DailyWellnessLog log = getOrCreateLog(user, date);
        recalculateNutritionTotals(log, user.getId(), date);
        return getOverview(user, date);
    }

    @Transactional(readOnly = true)
    public Optional<DailyWellnessDTO> findTodaySummary(Long userId) {
        return logRepository.findByUserIdAndLogDate(userId, LocalDate.now()).map(WellnessService::toDTO);
    }

    /** Recalculates today's macro targets when a user changes their fitnessGoal (if today's log exists). */
    @Transactional
    public void recalculateTodayTargetsIfPresent(User user) {
        logRepository.findByUserIdAndLogDate(user.getId(), LocalDate.now()).ifPresent(log -> {
            applyRecommendedTargetsPreservingCoachOverrides(user, log, log.getBodyWeightKg());
            log.setUpdatedAt(LocalDateTime.now());
            logRepository.save(log);
        });
    }

    /** Patches today's existing log with coach macro targets without ever creating an empty row. */
    @Transactional
    public void patchTodayLogWithCoachTargetsIfPresent(Long userId, Integer targetCalories, Integer targetProteinG) {
        if (targetCalories == null && targetProteinG == null) return;
        logRepository.findByUserIdAndLogDate(userId, LocalDate.now()).ifPresent(log -> {
            applyCoachMacroTargets(log, targetCalories, targetProteinG);
            log.setUpdatedAt(LocalDateTime.now());
            logRepository.save(log);
        });
    }

    /**
     * Syncs body weight from today's body measurement entry into today's DailyWellnessLog
     * without fabricating fake sleep, wellbeing check-ins, or meals.
     */
    @Transactional
    public void syncTodayWeightFromMeasurement(User user, Double weightKg) {
        syncWeightFromMeasurement(user, LocalDate.now(), weightKg);
    }

    /**
     * Syncs body weight from a body measurement entry into the matching DailyWellnessLog date
     * (supporting cross-midnight timezone drift across today +/- 1 day) without fabricating
     * fake sleep, wellbeing check-ins, or meals.
     */
    @Transactional
    public void syncWeightFromMeasurement(User user, LocalDate date, Double weightKg) {
        if (date == null || weightKg == null || !Double.isFinite(weightKg)) return;
        DailyWellnessLog log = getOrCreateLog(user, date);
        Double prev = log.getBodyWeightKg();
        log.setBodyWeightKg(weightKg);
        if (prev == null || Math.abs(prev - weightKg) >= 0.05) {
            applyRecommendedTargetsPreservingCoachOverrides(user, log, weightKg);
        }
        log.setUpdatedAt(LocalDateTime.now());
        logRepository.save(log);
    }

    private void recalculateNutritionTotals(DailyWellnessLog log, Long userId, LocalDate date) {
        List<NutritionEntry> entries = nutritionEntryRepository.findByUserIdAndLogDateOrderByCreatedAtAsc(userId, date);
        int kcal = 0, p = 0, c = 0, f = 0;
        for (NutritionEntry e : entries) {
            kcal += e.getCalories();
            p += e.getProteinG();
            c += e.getCarbsG();
            f += e.getFatG();
        }
        log.setCaloriesConsumed(kcal);
        log.setProteinG(p);
        log.setCarbsG(c);
        log.setFatG(f);
        log.setUpdatedAt(LocalDateTime.now());
        logRepository.save(log);
    }

    private DailyWellnessLog getOrCreateLog(User user, LocalDate date) {
        return logRepository.findByUserIdAndLogDate(user.getId(), date).orElseGet(() -> {
            try {
                TransactionTemplate tx = new TransactionTemplate(transactionManager);
                tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
                tx.executeWithoutResult(status -> {
                    User ref = userRepository.getReferenceById(user.getId());
                    DailyWellnessLog fresh = buildDefaultLog(user, date);
                    fresh.setUser(ref);
                    logRepository.saveAndFlush(fresh);
                });
            } catch (DataIntegrityViolationException ignored) {
                // Another concurrent transaction inserted this user/date row first.
            }
            return logRepository.findByUserIdAndLogDate(user.getId(), date)
                    .orElseGet(() -> logRepository.saveAndFlush(buildDefaultLog(user, date)));
        });
    }

    private DailyWellnessLog buildDefaultLog(User user, LocalDate date) {
        Double lastWeight = logRepository
                .findFirstByUserIdAndBodyWeightKgIsNotNullAndLogDateLessThanEqualOrderByLogDateDesc(user.getId(), date)
                .map(DailyWellnessLog::getBodyWeightKg)
                .orElse(null);
        MacroTargets targets = recommendedTargets(user.getFitnessGoal(), lastWeight);
        DailyWellnessLog log = DailyWellnessLog.builder()
                .user(user)
                .logDate(date)
                .caloriesTarget(targets.calories)
                .proteinTargetG(targets.protein)
                .carbsTargetG(targets.carbs)
                .fatTargetG(targets.fat)
                .waterTargetMl(targets.waterMl)
                .bodyWeightKg(lastWeight)
                .wellbeingCheckInLogged(false)
                .updatedAt(LocalDateTime.now())
                .build();

        // Inherit active coach macro targets when configured by an organization coach
        List<OrganizationMember> coachTargets = organizationMemberRepository.findCoachMacroTargetsForUser(user.getId());
        if (!coachTargets.isEmpty()) {
            OrganizationMember best = coachTargets.get(0);
            applyCoachMacroTargets(log, best.getTargetCalories(), best.getTargetProteinG());
        }
        return log;
    }

    private void applyRecommendedTargetsPreservingCoachOverrides(User user, DailyWellnessLog log, Double weightKg) {
        MacroTargets targets = recommendedTargets(user.getFitnessGoal(), weightKg);
        log.setCaloriesTarget(targets.calories);
        log.setProteinTargetG(targets.protein);
        log.setCarbsTargetG(targets.carbs);
        log.setFatTargetG(targets.fat);
        log.setWaterTargetMl(targets.waterMl);

        List<OrganizationMember> coachTargets = organizationMemberRepository.findCoachMacroTargetsForUser(user.getId());
        if (!coachTargets.isEmpty()) {
            OrganizationMember best = coachTargets.get(0);
            applyCoachMacroTargets(log, best.getTargetCalories(), best.getTargetProteinG());
        }
    }

    private static void applyCoachMacroTargets(DailyWellnessLog log, Integer targetCalories, Integer targetProteinG) {
        if (targetCalories != null) log.setCaloriesTarget(targetCalories);
        if (targetProteinG != null) log.setProteinTargetG(targetProteinG);
        if (targetCalories != null || targetProteinG != null) {
            int cal = log.getCaloriesTarget();
            int prot = log.getProteinTargetG();
            int fat = log.getFatTargetG();
            int carbs = Math.max(60, (cal - prot * 4 - fat * 9) / 4);
            log.setCarbsTargetG(carbs);
        }
    }

    private void awardDailyWellnessXpIfEligible(Long userId, DailyWellnessLog log) {
        LocalDate today = LocalDate.now();
        if (!today.equals(log.getLogDate())) return;
        LocalDateTime dayStart = today.atStartOfDay();

        int earnedSoFar = computeWellnessXpEarnedToday(userId);
        if (earnedSoFar >= MAX_DAILY_WELLNESS_XP) return;

        if (Boolean.TRUE.equals(log.getWellbeingCheckInLogged())) {
            int award = Math.min(XP_CHECKIN, MAX_DAILY_WELLNESS_XP - earnedSoFar);
            if (award > 0) {
                earnedSoFar += progressService.awardUniqueDailyBonusXp(
                        userId, TAG_CHECKIN, award, TAG_CHECKIN + " Check-in diario", dayStart);
            }
        }
        if (earnedSoFar < MAX_DAILY_WELLNESS_XP
                && log.getWaterTargetMl() > 0 && log.getWaterMl() >= log.getWaterTargetMl()) {
            int award = Math.min(XP_HYDRATION, MAX_DAILY_WELLNESS_XP - earnedSoFar);
            if (award > 0) {
                earnedSoFar += progressService.awardUniqueDailyBonusXp(
                        userId, TAG_HYDRATION, award, TAG_HYDRATION + " Objetivo de agua", dayStart);
            }
        }
        if (earnedSoFar < MAX_DAILY_WELLNESS_XP
                && log.getProteinTargetG() > 0 && log.getProteinG() >= log.getProteinTargetG()) {
            int award = Math.min(XP_PROTEIN, MAX_DAILY_WELLNESS_XP - earnedSoFar);
            if (award > 0) {
                progressService.awardUniqueDailyBonusXp(
                        userId, TAG_PROTEIN, award, TAG_PROTEIN + " Objetivo de proteína", dayStart);
            }
        }
    }

    private int computeWellnessXpEarnedToday(Long userId) {
        LocalDateTime dayStart = LocalDate.now().atStartOfDay();
        int total = 0;
        if (xpEventRepository.existsByUserIdAndDescriptionContainingAndCreatedAtGreaterThanEqual(userId, TAG_CHECKIN, dayStart)) {
            total += XP_CHECKIN;
        }
        if (xpEventRepository.existsByUserIdAndDescriptionContainingAndCreatedAtGreaterThanEqual(userId, TAG_HYDRATION, dayStart)) {
            total += XP_HYDRATION;
        }
        if (xpEventRepository.existsByUserIdAndDescriptionContainingAndCreatedAtGreaterThanEqual(userId, TAG_PROTEIN, dayStart)) {
            total += XP_PROTEIN;
        }
        return Math.min(MAX_DAILY_WELLNESS_XP, total);
    }

    private static void validateWriteDate(LocalDate date) {
        LocalDate today = LocalDate.now();
        if (date.isBefore(today.minusDays(365)) || date.isAfter(today.plusDays(1))) {
            throw new BadRequestException("Fecha fuera del rango permitido (últimos 365 días hasta mañana).");
        }
    }

    public record MacroTargets(int calories, int protein, int carbs, int fat, int waterMl) {}

    public static MacroTargets recommendedTargets(String fitnessGoal, Double weightKg) {
        double w = weightKg != null ? Math.max(40.0, Math.min(160.0, weightKg)) : 75.0;
        String goal = fitnessGoal != null ? fitnessGoal.toUpperCase() : "GENERAL";
        int calories;
        double proteinFactor;
        switch (goal) {
            case "HYPERTROPHY" -> {
                calories = (int) Math.round(w * 34);
                proteinFactor = 2.0;
            }
            case "STRENGTH" -> {
                calories = (int) Math.round(w * 33);
                proteinFactor = 2.0;
            }
            case "FAT_LOSS" -> {
                calories = (int) Math.round(w * 25);
                proteinFactor = 2.2;
            }
            case "ENDURANCE" -> {
                calories = (int) Math.round(w * 35);
                proteinFactor = 1.7;
            }
            default -> {
                calories = (int) Math.round(w * 30);
                proteinFactor = 1.8;
            }
        }
        int protein = (int) Math.round(w * proteinFactor);
        int fat = (int) Math.round(w * 0.85);
        int carbs = Math.max(80, (calories - protein * 4 - fat * 9) / 4);
        int waterMl = (int) Math.round(Math.max(2200, Math.min(4500, w * 38)));
        return new MacroTargets(calories, protein, carbs, fat, waterMl);
    }

    /**
     * Recovery-state readiness score (15-100), strictly monotonic with sleep, energy, low stress,
     * and low soreness — zero breakfast penalty cliff and zero 0h-sleep paradox.
     */
    public static int computeReadinessScore(DailyWellnessLog log) {
        if (!Boolean.TRUE.equals(log.getWellbeingCheckInLogged())) {
            return 70;
        }
        double sleepHours = log.getSleepHours() != null ? Math.max(0.0, log.getSleepHours()) : 0.0;
        double sleepScore = Math.min(45.0, (sleepHours / 8.0) * 45.0);

        int energy = clamp(log.getEnergyLevel() != null ? log.getEnergyLevel() : 3, 1, 5);
        double energyScore = ((energy - 1) / 4.0) * 25.0;

        int stress = clamp(log.getStressLevel() != null ? log.getStressLevel() : 2, 1, 5);
        double stressScore = ((5 - stress) / 4.0) * 20.0;

        int soreness = clamp(log.getSorenessLevel() != null ? log.getSorenessLevel() : 2, 1, 5);
        double sorenessScore = ((5 - soreness) / 4.0) * 10.0;

        return (int) Math.max(15, Math.min(100, Math.round(sleepScore + energyScore + stressScore + sorenessScore)));
    }

    public static String readinessLabel(int score) {
        if (score >= 80) return "Óptimo para rendir al máximo";
        if (score >= 60) return "Buen estado · Entreno sólido";
        if (score >= 45) return "Moderado · Prioriza técnica";
        return "Fatiga alta · Prioriza descanso e hidratación";
    }

    private static String buildCoachInsight(DailyWellnessDTO d) {
        if (!Boolean.TRUE.equals(d.getWellbeingCheckInLogged())) {
            return "Registra tu sueño, energía y estrés de hoy para calcular tu Readiness real y ganar +15 XP.";
        }
        if (d.getSleepHours() != null && d.getSleepHours() < 6.5) {
            return "Dormiste " + String.format(java.util.Locale.US, "%.1f", d.getSleepHours())
                    + " h: reduce 1 serie de aislamiento hoy y prioriza hidratación.";
        }
        if (d.getReadinessScore() != null && d.getReadinessScore() < 45) {
            return "Readiness bajo (" + d.getReadinessScore() + "/100): prioriza movilidad, técnica limpia y descanso.";
        }
        int remainingProtein = Math.max(0, d.getProteinTargetG() - d.getProteinG());
        if (d.getProteinG() > 0 && remainingProtein > 40) {
            return "Te faltan " + remainingProtein + " g de proteína para cerrar tu objetivo de hoy (+25 XP).";
        }
        int remainingWater = Math.max(0, d.getWaterTargetMl() - d.getWaterMl());
        if (remainingWater >= 750) {
            return "Añade " + remainingWater + " ml de agua para maximizar tu fuerza y ganar +20 XP.";
        }
        return "Readiness en " + d.getReadinessScore() + "/100: recuperación y hábitos alineados para progresar.";
    }

    public static DailyWellnessDTO toDTO(DailyWellnessLog log) {
        return toDTO(log, null);
    }

    public static DailyWellnessDTO toDTO(DailyWellnessLog log, Integer wellnessXpEarnedToday) {
        int score = computeReadinessScore(log);
        return DailyWellnessDTO.builder()
                .date(log.getLogDate())
                .caloriesConsumed(log.getCaloriesConsumed())
                .caloriesTarget(log.getCaloriesTarget())
                .proteinG(log.getProteinG())
                .proteinTargetG(log.getProteinTargetG())
                .carbsG(log.getCarbsG())
                .carbsTargetG(log.getCarbsTargetG())
                .fatG(log.getFatG())
                .fatTargetG(log.getFatTargetG())
                .waterMl(log.getWaterMl())
                .waterTargetMl(log.getWaterTargetMl())
                .sleepHours(log.getSleepHours())
                .energyLevel(log.getEnergyLevel())
                .stressLevel(log.getStressLevel())
                .sorenessLevel(log.getSorenessLevel())
                .wellbeingCheckInLogged(Boolean.TRUE.equals(log.getWellbeingCheckInLogged()))
                .bodyWeightKg(log.getBodyWeightKg())
                .steps(log.getSteps())
                .notes(log.getNotes())
                .readinessScore(score)
                .readinessLabel(readinessLabel(score))
                .wellnessXpEarnedToday(wellnessXpEarnedToday)
                .build();
    }

    private static NutritionEntryDTO toMealDTO(NutritionEntry e) {
        return NutritionEntryDTO.builder()
                .id(e.getId())
                .logDate(e.getLogDate())
                .mealType(e.getMealType())
                .name(e.getName())
                .calories(e.getCalories())
                .proteinG(e.getProteinG())
                .carbsG(e.getCarbsG())
                .fatG(e.getFatG())
                .createdAt(e.getCreatedAt())
                .build();
    }

    private static int clamp(int value, int min, int max) {
        return Math.max(min, Math.min(max, value));
    }
}
