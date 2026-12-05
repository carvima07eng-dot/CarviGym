package com.carvigym.api.wellness.service;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.gamification.service.BadgeService;
import com.carvigym.api.gamification.service.ChallengeService;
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
import java.util.Locale;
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
    private final ChallengeService challengeService;
    private final BadgeService badgeService;
    private final UserRepository userRepository;
    private final PlatformTransactionManager transactionManager;

    @Transactional(readOnly = true)
    public WellnessOverviewDTO getOverview(User user, LocalDate requestedDate) {
        User freshUser = userRepository.findById(user.getId()).orElse(user);
        LocalDate date = requestedDate != null ? requestedDate : LocalDate.now();
        DailyWellnessLog log = logRepository.findByUserIdAndLogDate(user.getId(), date)
                .orElseGet(() -> buildDefaultLog(freshUser, date));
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
        User managedUser = userRepository.findById(user.getId()).orElse(user);
        DailyWellnessLog log = getOrCreateLogForUpdate(managedUser, date);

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
        if (req.getWaterTargetMl() != null) {
            log.setWaterTargetMl(req.getWaterTargetMl());
            managedUser.setCustomWaterTargetMl(req.getWaterTargetMl());
        }
        if (req.getCaloriesTarget() != null) {
            log.setCaloriesTarget(req.getCaloriesTarget());
            managedUser.setCustomCaloriesTarget(req.getCaloriesTarget());
        }
        if (req.getProteinTargetG() != null) {
            log.setProteinTargetG(req.getProteinTargetG());
            managedUser.setCustomProteinTargetG(req.getProteinTargetG());
        }
        if (req.getCarbsTargetG() != null) {
            log.setCarbsTargetG(req.getCarbsTargetG());
            managedUser.setCustomCarbsTargetG(req.getCarbsTargetG());
        }
        if (req.getFatTargetG() != null) {
            log.setFatTargetG(req.getFatTargetG());
            managedUser.setCustomFatTargetG(req.getFatTargetG());
        }
        if (explicitMacroOverride) {
            userRepository.save(managedUser);
        }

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
                applyTargetsWithPrecedence(managedUser, log, req.getBodyWeightKg());
            }
        }
        boolean stepsOrWellbeingChanged = wellbeingInputProvided || req.getSteps() != null;
        if (req.getSteps() != null) log.setSteps(req.getSteps());
        if (req.getNotes() != null) {
            String trimmed = req.getNotes().trim();
            log.setNotes(trimmed.isEmpty() ? null : trimmed);
        }
        log.setUpdatedAt(LocalDateTime.now());
        logRepository.saveAndFlush(log);

        // Lock order: DailyWellnessLog -> ChallengeParticipant -> UserProgress (prevents AB-BA deadlocks)
        if (stepsOrWellbeingChanged) {
            challengeService.updateProgressForWellness(managedUser.getId());
        }
        awardDailyWellnessXpIfEligible(managedUser.getId(), log);
        if (wellbeingInputProvided || req.getWaterMl() != null || req.getAddWaterMl() != null) {
            badgeService.checkAndAwardBadgesWithXp(managedUser.getId());
        }
        return getOverview(managedUser, date);
    }

    @Transactional
    public WellnessOverviewDTO addMeal(User user, AddMealRequest req) {
        LocalDate date = req.getDate() != null ? req.getDate() : LocalDate.now();
        validateWriteDate(date);
        User managedUser = userRepository.findById(user.getId()).orElse(user);
        DailyWellnessLog log = getOrCreateLogForUpdate(managedUser, date);

        NutritionEntry entry = NutritionEntry.builder()
                .user(managedUser)
                .logDate(date)
                .mealType(req.getMealType())
                .name(req.getName().trim())
                .calories(req.getCalories())
                .proteinG(req.getProteinG() != null ? req.getProteinG() : 0)
                .carbsG(req.getCarbsG() != null ? req.getCarbsG() : 0)
                .fatG(req.getFatG() != null ? req.getFatG() : 0)
                .createdAt(LocalDateTime.now())
                .build();
        nutritionEntryRepository.saveAndFlush(entry);
        recalculateNutritionTotals(log, managedUser.getId(), date);
        awardDailyWellnessXpIfEligible(managedUser.getId(), log);
        return getOverview(managedUser, date);
    }

    @Transactional
    public WellnessOverviewDTO deleteMeal(User user, Long mealId) {
        NutritionEntry entry = nutritionEntryRepository.findByIdAndUserId(mealId, user.getId())
                .orElseThrow(() -> new ResourceNotFoundException("Comida no encontrada"));
        LocalDate date = entry.getLogDate();
        validateWriteDate(date);
        User managedUser = userRepository.findById(user.getId()).orElse(user);
        DailyWellnessLog log = getOrCreateLogForUpdate(managedUser, date);
        nutritionEntryRepository.delete(entry);
        nutritionEntryRepository.flush();
        recalculateNutritionTotals(log, managedUser.getId(), date);
        return getOverview(managedUser, date);
    }

    @Transactional
    public TdeeCalculatorResponse calculateTdee(User user, TdeeCalculatorRequest req) {
        String sex = req.getBiologicalSex().trim().toUpperCase(Locale.ROOT);
        if (!sex.equals("MALE") && !sex.equals("FEMALE") && !sex.equals("OTHER")) {
            throw new BadRequestException("Sexo biológico no válido. Usa MALE, FEMALE u OTHER.");
        }
        String activity = req.getActivityLevel().trim().toUpperCase(Locale.ROOT);
        double activityMultiplier = switch (activity) {
            case "SEDENTARY" -> 1.2;
            case "LIGHT" -> 1.375;
            case "MODERATE" -> 1.55;
            case "ACTIVE" -> 1.725;
            case "VERY_ACTIVE" -> 1.9;
            default -> throw new BadRequestException(
                    "Nivel de actividad no válido. Usa SEDENTARY, LIGHT, MODERATE, ACTIVE o VERY_ACTIVE.");
        };

        int currentYear = LocalDate.now().getYear();
        int resolvedAge;
        int resolvedBirthYear;
        if (req.getAge() != null) {
            resolvedAge = req.getAge();
            resolvedBirthYear = currentYear - resolvedAge;
        } else if (req.getBirthYear() != null) {
            resolvedBirthYear = req.getBirthYear();
            resolvedAge = Math.max(14, Math.min(100, currentYear - resolvedBirthYear));
        } else {
            throw new BadRequestException("Indica tu edad o año de nacimiento.");
        }

        double sexOffset = switch (sex) {
            case "MALE" -> 5.0;
            case "FEMALE" -> -161.0;
            default -> -78.0;
        };

        double weightKg = req.getWeightKg();
        double heightCm = req.getHeightCm();
        int bmr = (int) Math.round(10.0 * weightKg + 6.25 * heightCm - 5.0 * resolvedAge + sexOffset);
        int tdee = (int) Math.round(bmr * activityMultiplier);

        User managedUser = userRepository.findById(user.getId()).orElse(user);
        String goal = req.getGoal() != null && !req.getGoal().isBlank()
                ? req.getGoal().trim().toUpperCase(Locale.ROOT)
                : (managedUser.getFitnessGoal() != null ? managedUser.getFitnessGoal().toUpperCase(Locale.ROOT) : "GENERAL");

        double goalFactor;
        double proteinPerKg;
        switch (goal) {
            case "FAT_LOSS" -> { goalFactor = 0.82; proteinPerKg = 2.2; }
            case "HYPERTROPHY" -> { goalFactor = 1.10; proteinPerKg = 2.0; }
            case "STRENGTH" -> { goalFactor = 1.05; proteinPerKg = 2.0; }
            case "ENDURANCE" -> { goalFactor = 1.08; proteinPerKg = 1.7; }
            default -> { goalFactor = 1.00; proteinPerKg = 1.8; goal = "GENERAL"; }
        }

        int targetCalories = Math.max(1200, (int) Math.round(tdee * goalFactor));
        int proteinG = (int) Math.round(weightKg * proteinPerKg);
        int fatG = (int) Math.round(weightKg * 0.85);
        int carbsG = Math.max(80, (targetCalories - proteinG * 4 - fatG * 9) / 4);
        int waterMl = (int) Math.round(Math.max(2200, Math.min(4500, weightKg * 38.0)));

        boolean applied = false;
        if (Boolean.TRUE.equals(req.getApplyToProfile())) {
            managedUser.setBiologicalSex(sex);
            managedUser.setBirthYear(resolvedBirthYear);
            managedUser.setActivityLevel(activity);
            managedUser.setCustomCaloriesTarget(targetCalories);
            managedUser.setCustomProteinTargetG(proteinG);
            managedUser.setCustomCarbsTargetG(carbsG);
            managedUser.setCustomFatTargetG(fatG);
            managedUser.setCustomWaterTargetMl(waterMl);
            userRepository.save(managedUser);

            logRepository.findByUserIdAndLogDateForUpdate(managedUser.getId(), LocalDate.now()).ifPresent(todayLog -> {
                applyTargetsWithPrecedence(managedUser, todayLog, weightKg);
                todayLog.setUpdatedAt(LocalDateTime.now());
                logRepository.save(todayLog);
            });
            applied = true;
        }

        return TdeeCalculatorResponse.builder()
                .bmr(bmr)
                .tdee(tdee)
                .targetCalories(targetCalories)
                .proteinG(proteinG)
                .carbsG(carbsG)
                .fatG(fatG)
                .waterMl(waterMl)
                .goal(goal)
                .activityLevel(activity)
                .biologicalSex(sex)
                .appliedToProfile(applied)
                .build();
    }

    @Transactional(readOnly = true)
    public Optional<DailyWellnessDTO> findTodaySummary(Long userId) {
        return logRepository.findByUserIdAndLogDate(userId, LocalDate.now()).map(WellnessService::toDTO);
    }

    /** Recalculates today's macro targets when a user changes their fitnessGoal (if today's log exists). */
    @Transactional
    public void recalculateTodayTargetsIfPresent(User user) {
        User managedUser = userRepository.findById(user.getId()).orElse(user);
        logRepository.findByUserIdAndLogDateForUpdate(managedUser.getId(), LocalDate.now()).ifPresent(log -> {
            applyTargetsWithPrecedence(managedUser, log, log.getBodyWeightKg());
            log.setUpdatedAt(LocalDateTime.now());
            logRepository.save(log);
        });
    }

    /** Patches today's existing log with coach macro targets without ever creating an empty row. */
    @Transactional
    public void patchTodayLogWithCoachTargetsIfPresent(Long userId, Integer targetCalories, Integer targetProteinG) {
        if (targetCalories == null && targetProteinG == null) return;
        logRepository.findByUserIdAndLogDateForUpdate(userId, LocalDate.now()).ifPresent(log -> {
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
     * fake sleep, wellbeing check-ins, or meals, and preserving custom/coach macro targets.
     */
    @Transactional
    public void syncWeightFromMeasurement(User user, LocalDate date, Double weightKg) {
        if (date == null || weightKg == null || !Double.isFinite(weightKg)) return;
        User managedUser = userRepository.findById(user.getId()).orElse(user);
        DailyWellnessLog log = getOrCreateLogForUpdate(managedUser, date);
        Double prev = log.getBodyWeightKg();
        log.setBodyWeightKg(weightKg);
        if (prev == null || Math.abs(prev - weightKg) >= 0.05) {
            applyTargetsWithPrecedence(managedUser, log, weightKg);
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
        logRepository.saveAndFlush(log);
    }

    /**
     * Acquires a PESSIMISTIC_WRITE lock on the (user_id, log_date) row, creating it safely if absent,
     * eliminating lost updates on concurrent +250ml water or meal additions.
     */
    private DailyWellnessLog getOrCreateLogForUpdate(User user, LocalDate date) {
        return logRepository.findByUserIdAndLogDateForUpdate(user.getId(), date).orElseGet(() -> {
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
            return logRepository.findByUserIdAndLogDateForUpdate(user.getId(), date)
                    .orElseGet(() -> logRepository.saveAndFlush(buildDefaultLog(user, date)));
        });
    }

    private DailyWellnessLog buildDefaultLog(User user, LocalDate date) {
        Double lastWeight = logRepository
                .findFirstByUserIdAndBodyWeightKgIsNotNullAndLogDateLessThanEqualOrderByLogDateDesc(user.getId(), date)
                .map(DailyWellnessLog::getBodyWeightKg)
                .orElse(null);
        DailyWellnessLog log = DailyWellnessLog.builder()
                .user(user)
                .logDate(date)
                .bodyWeightKg(lastWeight)
                .wellbeingCheckInLogged(false)
                .updatedAt(LocalDateTime.now())
                .build();
        applyTargetsWithPrecedence(user, log, lastWeight);
        return log;
    }

    /**
     * Strict macro target precedence:
     * 1. Coach override (active organization coaching target)
     * 2. User custom target (persisted on User via TDEE calculator or manual override)
     * 3. Auto-calculated target from fitnessGoal & weight
     */
    private void applyTargetsWithPrecedence(User user, DailyWellnessLog log, Double weightKg) {
        MacroTargets auto = recommendedTargets(user.getFitnessGoal(), weightKg);
        log.setCaloriesTarget(user.getCustomCaloriesTarget() != null ? user.getCustomCaloriesTarget() : auto.calories);
        log.setProteinTargetG(user.getCustomProteinTargetG() != null ? user.getCustomProteinTargetG() : auto.protein);
        log.setCarbsTargetG(user.getCustomCarbsTargetG() != null ? user.getCustomCarbsTargetG() : auto.carbs);
        log.setFatTargetG(user.getCustomFatTargetG() != null ? user.getCustomFatTargetG() : auto.fat);
        log.setWaterTargetMl(user.getCustomWaterTargetMl() != null ? user.getCustomWaterTargetMl() : auto.waterMl);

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
     * Recovery-state readiness score (15-100):
     * - Unlogged day returns neutral 70.
     * - Strictly monotonic with explicit sleep hours (0h < 4h < 6h < 7.5h < 8h).
     * - When sleepHours is null (user logged energy/stress without logging sleep), rescales across
     *   energy/stress/soreness so there is no unfair 45-point penalty.
     */
    public static int computeReadinessScore(DailyWellnessLog log) {
        if (!Boolean.TRUE.equals(log.getWellbeingCheckInLogged())) {
            return 70;
        }
        int energy = clamp(log.getEnergyLevel() != null ? log.getEnergyLevel() : 3, 1, 5);
        double energyScore = ((energy - 1) / 4.0) * 25.0;

        int stress = clamp(log.getStressLevel() != null ? log.getStressLevel() : 2, 1, 5);
        double stressScore = ((5 - stress) / 4.0) * 20.0;

        int soreness = clamp(log.getSorenessLevel() != null ? log.getSorenessLevel() : 2, 1, 5);
        double sorenessScore = ((5 - soreness) / 4.0) * 10.0;

        if (log.getSleepHours() == null) {
            double rescaled = ((energyScore + stressScore + sorenessScore) / 55.0) * 100.0;
            return (int) Math.max(15, Math.min(100, Math.round(rescaled)));
        }

        double sleepHours = Math.max(0.0, log.getSleepHours());
        double sleepScore = Math.min(45.0, (sleepHours / 8.0) * 45.0);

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
        if (d.getSleepHours() != null && d.getSleepHours() > 0 && d.getSleepHours() < 6.5) {
            return "Dormiste " + String.format(Locale.US, "%.1f", d.getSleepHours())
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
