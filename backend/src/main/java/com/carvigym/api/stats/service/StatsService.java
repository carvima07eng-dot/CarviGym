package com.carvigym.api.stats.service;

import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.common.util.OneRMCalculator;
import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.exercise.repository.ExerciseRepository;
import com.carvigym.api.ranking.dto.UserRankDTO;
import com.carvigym.api.ranking.service.RankingService;
import com.carvigym.api.stats.dto.*;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.wellness.entity.BodyMeasurement;
import com.carvigym.api.wellness.entity.DailyWellnessLog;
import com.carvigym.api.wellness.repository.BodyMeasurementRepository;
import com.carvigym.api.wellness.repository.DailyWellnessLogRepository;
import com.carvigym.api.wellness.service.WellnessService;
import com.carvigym.api.workout.entity.Workout;
import com.carvigym.api.workout.entity.WorkoutSet;
import com.carvigym.api.workout.repository.WorkoutRepository;
import com.carvigym.api.workout.repository.WorkoutSetRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.text.Normalizer;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.time.temporal.WeekFields;
import java.util.*;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
@Transactional(readOnly = true)
public class StatsService {

    private static final double DEFAULT_BODY_WEIGHT_KG = 75.0;

    private final WorkoutSetRepository workoutSetRepository;
    private final WorkoutRepository workoutRepository;
    private final ExerciseRepository exerciseRepository;
    private final UserRepository userRepository;
    private final RankingService rankingService;
    private final DailyWellnessLogRepository wellnessLogRepository;
    private final BodyMeasurementRepository bodyMeasurementRepository;

    public List<ProgressionDataDTO> getProgression(Long userId, Long exerciseId) {
        Exercise exercise = exerciseRepository.findById(exerciseId)
                .orElseThrow(() -> new ResourceNotFoundException("Ejercicio no encontrado"));
        if (!Boolean.TRUE.equals(exercise.getIsDefault())
                && (exercise.getCreatedBy() == null || !exercise.getCreatedBy().getId().equals(userId))) {
            throw new ForbiddenException("No tienes acceso a este ejercicio");
        }

        List<WorkoutSet> sets = workoutSetRepository.findByUserAndExerciseOrderByDate(userId, exerciseId);

        return sets.stream()
                .map(s -> {
                    Double e1rm = s.getEstimated1RM();
                    if ((e1rm == null || e1rm <= 0) && s.isWorkingSet() && s.getReps() != null && s.getReps() > 0) {
                        double weight = s.getWeight() != null ? s.getWeight() : 0.0;
                        e1rm = OneRMCalculator.calculate(weight, s.getReps());
                    }
                    return ProgressionDataDTO.builder()
                            .workoutId(s.getWorkout().getId())
                            .date(s.getCompletedAt())
                            .weight(s.getWeight())
                            .reps(s.getReps())
                            .estimated1RM(e1rm)
                            .build();
                })
                .collect(Collectors.toList());
    }

    public List<VolumeDataDTO> getWeeklyVolume(Long userId) {
        LocalDate now = LocalDate.now();
        DateTimeFormatter formatter = DateTimeFormatter.ofPattern("dd/MM");
        LocalDate firstWeekStart = now.minusWeeks(11).with(WeekFields.ISO.dayOfWeek(), 1);
        LocalDate lastWeekEnd = now.with(WeekFields.ISO.dayOfWeek(), 1).plusDays(7);

        Map<LocalDate, Double> volumeByWeek = new LinkedHashMap<>();
        for (int i = 11; i >= 0; i--) {
            LocalDate weekStart = now.minusWeeks(i).with(WeekFields.ISO.dayOfWeek(), 1);
            volumeByWeek.put(weekStart, 0.0);
        }

        List<Object[]> rows = workoutSetRepository.findCompletedSetVolumesBetween(
                userId, firstWeekStart.atStartOfDay(), lastWeekEnd.atStartOfDay());
        for (Object[] row : rows) {
            LocalDateTime completedAt = (LocalDateTime) row[0];
            double vol = row[1] != null ? ((Number) row[1]).doubleValue() : 0.0;
            if (completedAt != null) {
                LocalDate weekStart = completedAt.toLocalDate().with(WeekFields.ISO.dayOfWeek(), 1);
                if (volumeByWeek.containsKey(weekStart)) {
                    volumeByWeek.merge(weekStart, vol, Double::sum);
                }
            }
        }

        List<VolumeDataDTO> result = new ArrayList<>(volumeByWeek.size());
        for (Map.Entry<LocalDate, Double> entry : volumeByWeek.entrySet()) {
            LocalDate weekStart = entry.getKey();
            LocalDate weekEnd = weekStart.plusDays(6);
            result.add(VolumeDataDTO.builder()
                    .weekLabel(weekStart.format(formatter) + " - " + weekEnd.format(formatter))
                    .totalVolume(entry.getValue())
                    .build());
        }
        return result;
    }

    public List<MuscleDistributionDTO> getMuscleDistribution(Long userId) {
        LocalDateTime start = LocalDate.now().minusMonths(1).atStartOfDay();
        LocalDateTime end = LocalDateTime.now();

        List<Object[]> rows = workoutSetRepository.findVolumeByMuscleGroupBetween(userId, start, end);
        double total = 0;
        Map<MuscleGroup, Double> volumes = new LinkedHashMap<>();
        for (Object[] row : rows) {
            MuscleGroup mg = (MuscleGroup) row[0];
            double v = row[1] != null ? ((Number) row[1]).doubleValue() : 0.0;
            if (v > 0) {
                volumes.put(mg, v);
                total += v;
            }
        }

        List<MuscleDistributionDTO> result = new ArrayList<>();
        for (Map.Entry<MuscleGroup, Double> entry : volumes.entrySet()) {
            double pct = total > 0 ? (entry.getValue() / total) * 100 : 0;
            result.add(MuscleDistributionDTO.builder()
                    .muscleGroup(entry.getKey().name())
                    .volume(entry.getValue())
                    .percentage(Math.round(pct * 10.0) / 10.0)
                    .build());
        }

        result.sort((a, b) -> Double.compare(b.getVolume(), a.getVolume()));
        return result;
    }

    public List<PersonalRecordDTO> getPersonalRecords(Long userId) {
        return getPersonalRecords(userId, false);
    }

    public List<PersonalRecordDTO> getPersonalRecords(Long userId, boolean defaultExercisesOnly) {
        Map<Long, WorkoutSet> bestByExercise = new LinkedHashMap<>();
        Map<Long, Integer> bestFormByExercise = new HashMap<>();
        Map<Long, TreeMap<LocalDate, Double>> dailyBestByExercise = new HashMap<>();

        for (WorkoutSet ws : workoutSetRepository.findFinishedSetsOrderedByBest1RM(userId)) {
            if (!ws.isWorkingSet()) continue;
            if (defaultExercisesOnly && !Boolean.TRUE.equals(ws.getExercise().getIsDefault())) {
                continue;
            }
            Long exerciseId = ws.getExercise().getId();
            double effective1Rm = ws.getEstimated1RM() != null ? ws.getEstimated1RM() : 0.0;
            if (effective1Rm <= 0 && ws.getReps() != null && ws.getReps() > 0) {
                double weight = ws.getWeight() != null ? ws.getWeight() : 0.0;
                effective1Rm = OneRMCalculator.calculate(weight, ws.getReps());
            }
            WorkoutSet bestCandidate = bestByExercise.get(exerciseId);
            double bestCandidate1Rm = 0.0;
            if (bestCandidate != null) {
                bestCandidate1Rm = bestCandidate.getEstimated1RM() != null ? bestCandidate.getEstimated1RM() : 0.0;
                if (bestCandidate1Rm <= 0 && bestCandidate.getReps() != null && bestCandidate.getReps() > 0) {
                    double bw = bestCandidate.getWeight() != null ? bestCandidate.getWeight() : 0.0;
                    bestCandidate1Rm = OneRMCalculator.calculate(bw, bestCandidate.getReps());
                }
            }
            if (bestCandidate == null || effective1Rm > bestCandidate1Rm) {
                bestByExercise.put(exerciseId, ws);
            }
            if (ws.getFormScore() != null) {
                bestFormByExercise.merge(exerciseId, ws.getFormScore(), Math::max);
            }
            if (ws.getCompletedAt() != null && effective1Rm > 0) {
                LocalDate day = ws.getCompletedAt().toLocalDate();
                dailyBestByExercise
                        .computeIfAbsent(exerciseId, k -> new TreeMap<>())
                        .merge(day, effective1Rm, Math::max);
            }
        }

        List<PersonalRecordDTO> result = new ArrayList<>(bestByExercise.size());
        for (WorkoutSet ws : bestByExercise.values()) {
            Long exId = ws.getExercise().getId();
            TreeMap<LocalDate, Double> dailyMap = dailyBestByExercise.getOrDefault(exId, new TreeMap<>());

            double runningMax = 0.0;
            double prevPr = 0.0;
            int prCount = 0;
            for (Double dayBest : dailyMap.values()) {
                if (dayBest > runningMax) {
                    if (runningMax > 0.0) {
                        prevPr = runningMax;
                    }
                    runningMax = dayBest;
                    prCount++;
                }
            }

            Double previousBest1RM = null;
            Double delta1RM = null;
            Double deltaPercent = null;
            if (prevPr > 0.0 && runningMax > prevPr) {
                previousBest1RM = round1(prevPr);
                delta1RM = round1(runningMax - prevPr);
                deltaPercent = round1(((runningMax - prevPr) / prevPr) * 100.0);
            }

            List<Map.Entry<LocalDate, Double>> entries = new ArrayList<>(dailyMap.entrySet());
            int fromIdx = Math.max(0, entries.size() - 12);
            List<PrSparklinePointDTO> sparkline = new ArrayList<>(entries.size() - fromIdx);
            for (int i = fromIdx; i < entries.size(); i++) {
                Map.Entry<LocalDate, Double> e = entries.get(i);
                sparkline.add(PrSparklinePointDTO.builder()
                        .date(e.getKey())
                        .estimated1RM(round1(e.getValue()))
                        .build());
            }

            double best1Rm = ws.getEstimated1RM() != null ? ws.getEstimated1RM() : 0.0;
            if (best1Rm <= 0 && ws.getReps() != null && ws.getReps() > 0) {
                double weight = ws.getWeight() != null ? ws.getWeight() : 0.0;
                best1Rm = OneRMCalculator.calculate(weight, ws.getReps());
            }
            result.add(PersonalRecordDTO.builder()
                    .exerciseId(exId)
                    .exerciseName(ws.getExercise().getName())
                    .muscleGroup(ws.getExercise().getMuscleGroup().name())
                    .best1RM(best1Rm)
                    .previousBest1RM(previousBest1RM)
                    .delta1RM(delta1RM)
                    .deltaPercent(deltaPercent)
                    .prCount(Math.max(1, prCount))
                    .sparkline(sparkline)
                    .maxWeight(ws.getWeight())
                    .maxReps(ws.getReps())
                    .verified(Boolean.TRUE.equals(ws.getVerified()))
                    .bestFormScore(bestFormByExercise.get(exId))
                    .build());
        }
        return result;
    }

    public ComparisonDTO compareWithUser(Long myId, Long otherUserId) {
        User other = userRepository.findById(otherUserId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));

        long totalWorkouts = workoutRepository.countCompletedByUserId(otherUserId);
        List<UserRankDTO> ranks = rankingService.getMyRanks(otherUserId);
        List<PersonalRecordDTO> prs = getPersonalRecords(otherUserId, !otherUserId.equals(myId));
        List<PersonalRecordDTO> topPRs = prs.stream().limit(10).collect(Collectors.toList());

        return ComparisonDTO.builder()
                .userId(other.getId())
                .username(other.getUsername())
                .displayName(other.getDisplayName())
                .totalWorkouts(totalWorkouts)
                .ranks(ranks)
                .topPRs(topPRs)
                .build();
    }

    // ------------------------------------------------------------------ 16-Week Training Heatmap

    public TrainingHeatmapDTO getTrainingHeatmap(Long userId, int requestedWeeks) {
        int weeks = Math.max(4, Math.min(52, requestedWeeks));
        LocalDate endDate = LocalDate.now();
        int totalWindowDays = weeks * 7;
        LocalDate startDate = endDate.minusDays(totalWindowDays - 1L);

        LocalDateTime startDt = startDate.atStartOfDay();
        LocalDateTime endDt = endDate.plusDays(1).atStartOfDay();

        List<Workout> finished = workoutRepository.findFinishedSummariesBetween(userId, startDt, endDt);
        Map<Long, Integer> setsByWorkout = new HashMap<>();
        if (!finished.isEmpty()) {
            for (Object[] row : workoutSetRepository.countSetsByWorkoutBetween(userId, startDt, endDt)) {
                setsByWorkout.put(((Number) row[0]).longValue(), ((Number) row[1]).intValue());
            }
        }

        Map<LocalDate, Integer> workoutsByDay = new HashMap<>();
        Map<LocalDate, Integer> setsByDay = new HashMap<>();
        Map<LocalDate, Double> volumeByDay = new HashMap<>();
        for (Workout w : finished) {
            if (w.getFinishedAt() == null) continue;
            LocalDate day = w.getFinishedAt().toLocalDate();
            if (day.isBefore(startDate) || day.isAfter(endDate)) continue;
            workoutsByDay.merge(day, 1, Integer::sum);
            setsByDay.merge(day, setsByWorkout.getOrDefault(w.getId(), 0), Integer::sum);
            double vol = w.getTotalVolume() != null ? w.getTotalVolume() : 0.0;
            volumeByDay.merge(day, vol, Double::sum);
        }

        Map<LocalDate, Integer> readinessByDay = new HashMap<>();
        for (DailyWellnessLog log : wellnessLogRepository.findByUserIdAndLogDateBetweenOrderByLogDateAsc(
                userId, startDate, endDate)) {
            if (Boolean.TRUE.equals(log.getWellbeingCheckInLogged())) {
                readinessByDay.put(log.getLogDate(), WellnessService.computeReadinessScore(log));
            }
        }

        double bestDayVolume = 0.0;
        for (double v : volumeByDay.values()) {
            if (v > bestDayVolume) bestDayVolume = v;
        }

        int totalWorkouts = 0;
        double totalVolume = 0.0;
        int activeDays = 0;
        int longestStreak = 0;
        int runningStreak = 0;

        List<HeatmapDayDTO> days = new ArrayList<>(totalWindowDays);
        for (int i = 0; i < totalWindowDays; i++) {
            LocalDate day = startDate.plusDays(i);
            int wCount = workoutsByDay.getOrDefault(day, 0);
            int sCount = setsByDay.getOrDefault(day, 0);
            double vol = round1(volumeByDay.getOrDefault(day, 0.0));
            int intensity = computeHeatmapIntensity(wCount, sCount, vol, bestDayVolume);

            if (wCount > 0) {
                totalWorkouts += wCount;
                totalVolume += vol;
                activeDays++;
                runningStreak++;
                if (runningStreak > longestStreak) longestStreak = runningStreak;
            } else {
                runningStreak = 0;
            }

            days.add(HeatmapDayDTO.builder()
                    .date(day)
                    .workouts(wCount)
                    .sets(sCount)
                    .volumeKg(vol)
                    .intensityLevel(intensity)
                    .readinessScore(readinessByDay.get(day))
                    .build());
        }

        return TrainingHeatmapDTO.builder()
                .weeks(weeks)
                .startDate(startDate)
                .endDate(endDate)
                .totalWorkouts(totalWorkouts)
                .totalVolumeKg(round1(totalVolume))
                .activeDays(activeDays)
                .longestStreakInWindow(longestStreak)
                .bestDayVolumeKg(round1(bestDayVolume))
                .days(days)
                .build();
    }

    private static int computeHeatmapIntensity(int workouts, int sets, double volumeKg, double bestDayVolume) {
        if (workouts <= 0) return 0;
        if (bestDayVolume > 0 && volumeKg > 0) {
            double ratio = volumeKg / bestDayVolume;
            if (ratio >= 0.75) return 4;
            if (ratio >= 0.50) return 3;
            if (ratio >= 0.25) return 2;
            return 1;
        }
        if (sets >= 15) return 4;
        if (sets >= 10) return 3;
        if (sets >= 5) return 2;
        return 1;
    }

    // ------------------------------------------------------------------ Big 6 Strength Standards

    private record LiftSpec(String key, String displayName, MuscleGroup muscleGroup, double[] thresholds) {}
    private record BestLiftHit(double best1RmKg, boolean verified) {}

    private static final String[] TIER_NAMES = {
            "NOVICE", "BEGINNER", "INTERMEDIATE", "ADVANCED", "ELITE", "WORLD_CLASS"
    };
    private static final double[] TIER_SCORE_ANCHORS = {0.0, 20.0, 45.0, 70.0, 90.0, 100.0};

    private static final List<LiftSpec> BIG_SIX_LIFTS = List.of(
            new LiftSpec("SQUAT", "Sentadilla", MuscleGroup.QUADRICEPS, new double[]{1.00, 1.50, 2.00, 2.50, 3.00}),
            new LiftSpec("BENCH", "Press Banca", MuscleGroup.CHEST, new double[]{0.75, 1.15, 1.50, 1.85, 2.25}),
            new LiftSpec("DEADLIFT", "Peso Muerto", MuscleGroup.HAMSTRINGS, new double[]{1.25, 1.75, 2.25, 2.75, 3.25}),
            new LiftSpec("OHP", "Press Militar", MuscleGroup.SHOULDERS, new double[]{0.50, 0.75, 1.00, 1.25, 1.55}),
            new LiftSpec("ROW", "Remo con Barra", MuscleGroup.BACK, new double[]{0.65, 1.00, 1.30, 1.60, 1.95}),
            new LiftSpec("PULL_UP", "Dominadas", MuscleGroup.BACK, new double[]{0.85, 1.15, 1.40, 1.70, 2.00})
    );

    public StrengthStandardsDTO getStrengthStandards(Long userId) {
        double bodyWeightKg = resolveLatestBodyWeightKg(userId);

        Map<String, BestLiftHit> bestHits = new HashMap<>();
        for (WorkoutSet ws : workoutSetRepository.findFinishedSetsOrderedByBest1RM(userId)) {
            if (ws.getExercise() == null) continue;
            String liftKey = matchBigSixLiftKey(ws.getExercise().getName());
            if (liftKey == null) continue;

            double e1rm;
            if ("PULL_UP".equals(liftKey) && ws.getReps() != null && ws.getReps() > 0) {
                double loggedWeight = ws.getWeight() != null ? ws.getWeight() : 0.0;
                double effectiveLoad;
                if (loggedWeight <= 0.0) {
                    effectiveLoad = bodyWeightKg;
                } else if (loggedWeight < bodyWeightKg) {
                    effectiveLoad = bodyWeightKg + loggedWeight;
                } else {
                    effectiveLoad = loggedWeight;
                }
                e1rm = OneRMCalculator.calculate(effectiveLoad, ws.getReps());
            } else {
                e1rm = ws.getEstimated1RM() != null ? ws.getEstimated1RM() : 0.0;
                if (e1rm <= 0.0 && ws.getWeight() != null && ws.getWeight() > 0
                        && ws.getReps() != null && ws.getReps() > 0) {
                    e1rm = OneRMCalculator.calculate(ws.getWeight(), ws.getReps());
                }
            }
            if (e1rm <= 0.0) continue;

            boolean verified = Boolean.TRUE.equals(ws.getVerified());
            BestLiftHit prev = bestHits.get(liftKey);
            if (prev == null || e1rm > prev.best1RmKg()
                    || (Math.abs(e1rm - prev.best1RmKg()) < 0.01 && verified && !prev.verified())) {
                bestHits.put(liftKey, new BestLiftHit(e1rm, verified));
            }
        }

        List<LiftStandardDTO> lifts = new ArrayList<>(BIG_SIX_LIFTS.size());
        double scoreSum = 0.0;
        double squat1Rm = 0.0;
        double bench1Rm = 0.0;
        double deadlift1Rm = 0.0;

        for (LiftSpec spec : BIG_SIX_LIFTS) {
            BestLiftHit hit = bestHits.get(spec.key());
            double best1Rm = hit != null ? round1(hit.best1RmKg()) : 0.0;
            boolean verified = hit != null && hit.verified();
            double rawRatio = best1Rm > 0 ? best1Rm / bodyWeightKg : 0.0;

            LiftStandardDTO dto = evaluateLiftStandard(spec, best1Rm, rawRatio, bodyWeightKg, verified);
            lifts.add(dto);
            scoreSum += computeLiftScore(rawRatio, spec.thresholds());

            if ("SQUAT".equals(spec.key())) squat1Rm = best1Rm;
            else if ("BENCH".equals(spec.key())) bench1Rm = best1Rm;
            else if ("DEADLIFT".equals(spec.key())) deadlift1Rm = best1Rm;
        }

        int overallScore = (int) Math.max(0, Math.min(100, Math.round(scoreSum / BIG_SIX_LIFTS.size())));
        String overallTier = overallTierForScore(overallScore);
        double powerTotalKg = round1(squat1Rm + bench1Rm + deadlift1Rm);
        double dotsScore = computeDotsScore(powerTotalKg, bodyWeightKg);

        return StrengthStandardsDTO.builder()
                .bodyWeightKg(round1(bodyWeightKg))
                .overallScore(overallScore)
                .overallTier(overallTier)
                .powerTotalKg(powerTotalKg)
                .dotsScore(dotsScore)
                .lifts(lifts)
                .build();
    }

    private double resolveLatestBodyWeightKg(Long userId) {
        Optional<BodyMeasurement> measOpt = bodyMeasurementRepository
                .findFirstByUserIdAndWeightKgIsNotNullOrderByMeasuredOnDesc(userId);
        Optional<DailyWellnessLog> logOpt = wellnessLogRepository
                .findFirstByUserIdAndBodyWeightKgIsNotNullOrderByLogDateDesc(userId);

        Double chosen = null;
        if (measOpt.isPresent() && logOpt.isPresent()) {
            BodyMeasurement m = measOpt.get();
            DailyWellnessLog l = logOpt.get();
            if (m.getMeasuredOn().isAfter(l.getLogDate())) {
                chosen = m.getWeightKg();
            } else if (l.getLogDate().isAfter(m.getMeasuredOn())) {
                chosen = l.getBodyWeightKg();
            } else if (!l.getLogDate().isBefore(LocalDate.now().minusDays(1))
                    && !l.getLogDate().isAfter(LocalDate.now().plusDays(1))) {
                // Recent BodyMeasurement (today +/- 1d) syncs forward to DailyWellnessLog when weight is provided,
                // whereas subsequent DailyWellnessLog weight edits do not sync back.
                chosen = l.getBodyWeightKg();
            } else if (l.getUpdatedAt() != null && m.getCreatedAt() != null && l.getUpdatedAt().isAfter(m.getCreatedAt())) {
                chosen = l.getBodyWeightKg();
            } else {
                chosen = m.getWeightKg();
            }
        } else if (measOpt.isPresent()) {
            chosen = measOpt.get().getWeightKg();
        } else if (logOpt.isPresent()) {
            chosen = logOpt.get().getBodyWeightKg();
        }
        if (chosen == null || !Double.isFinite(chosen) || chosen <= 0) {
            return DEFAULT_BODY_WEIGHT_KG;
        }
        return Math.max(25.0, Math.min(350.0, chosen));
    }

    public static String matchBigSixLiftKey(String rawName) {
        if (rawName == null || rawName.isBlank()) return null;
        String n = Normalizer.normalize(rawName, Normalizer.Form.NFD)
                .replaceAll("\\p{M}", "")
                .toLowerCase(Locale.ROOT)
                .trim();

        // 1. Squat (exclude Bulgarian / Hack / Front / Sumo / Goblet variants)
        if ((n.contains("sentadilla") || n.contains("squat"))
                && !n.contains("bulgara") && !n.contains("bulgarian")
                && !n.contains("hack") && !n.contains("frontal") && !n.contains("front")
                && !n.contains("sumo") && !n.contains("goblet") && !n.contains("split")) {
            return "SQUAT";
        }
        // 2. Bench Press (barbell flat bench; exclude dumbbell / incline / decline / close-grip / machine)
        if ((n.contains("press banca") || n.contains("press de banca") || n.contains("bench press"))
                && !n.contains("mancuerna") && !n.contains("dumbbell")
                && !n.contains("inclinado") && !n.contains("incline")
                && !n.contains("declinado") && !n.contains("decline")
                && !n.contains("cerrado") && !n.contains("close")
                && !n.contains("maquina") && !n.contains("machine")) {
            return "BENCH";
        }
        // 3. Deadlift (conventional / sumo; exclude Romanian / RDL / stiff-leg)
        if ((n.contains("peso muerto") || n.contains("deadlift"))
                && !n.contains("rumano") && !n.contains("romanian")
                && !n.contains("rdl") && !n.contains("rigidas") && !n.contains("stiff")) {
            return "DEADLIFT";
        }
        // 4. Overhead / Military Press (barbell; exclude dumbbell & machine variants)
        if ((n.contains("press militar") || n.contains("overhead press")
                || n.contains("military press") || n.equals("ohp"))
                && !n.contains("mancuerna") && !n.contains("dumbbell")
                && !n.contains("maquina") && !n.contains("machine")) {
            return "OHP";
        }
        // 5. Barbell Row
        if (n.contains("remo con barra") || n.contains("barbell row")
                || n.contains("pendlay row") || n.contains("bent over row")) {
            return "ROW";
        }
        // 6. Pull-ups / Chin-ups (exclude assisted machine variants)
        if ((n.contains("dominada") || n.contains("pull up") || n.contains("pull-up")
                || n.contains("pullup") || n.contains("chin up") || n.contains("chin-up"))
                && !n.contains("asistida") && !n.contains("assisted")
                && !n.contains("maquina") && !n.contains("machine")) {
            return "PULL_UP";
        }
        return null;
    }

    private static LiftStandardDTO evaluateLiftStandard(LiftSpec spec, double best1RmKg, double rawRatio,
                                                        double bodyWeightKg, boolean verified) {
        double[] t = spec.thresholds();
        int tierIdx = 0;
        while (tierIdx < t.length && rawRatio >= t[tierIdx] - 1e-9) {
            tierIdx++;
        }
        String tier = TIER_NAMES[tierIdx];
        String nextTierName;
        double progressPct;
        double kgToNext;

        if (tierIdx >= t.length) {
            nextTierName = null;
            progressPct = 100.0;
            kgToNext = 0.0;
        } else {
            nextTierName = TIER_NAMES[tierIdx + 1];
            double lower = tierIdx == 0 ? 0.0 : t[tierIdx - 1];
            double upper = t[tierIdx];
            double rawPct = upper > lower ? ((rawRatio - lower) / (upper - lower)) * 100.0 : 0.0;
            progressPct = round1(Math.max(0.0, Math.min(99.9, rawPct)));
            double targetKg = upper * bodyWeightKg;
            double gap = targetKg - best1RmKg;
            kgToNext = gap > 0.0 ? Math.max(0.1, round1(gap)) : 0.0;
        }

        return LiftStandardDTO.builder()
                .liftKey(spec.key())
                .liftName(spec.displayName())
                .muscleGroup(spec.muscleGroup().name())
                .best1RmKg(best1RmKg)
                .bodyWeightRatio(round2(rawRatio))
                .tier(tier)
                .tierProgressPct(progressPct)
                .nextTierName(nextTierName)
                .kgToNextTier(kgToNext)
                .verified(verified)
                .build();
    }

    private static double computeLiftScore(double ratio, double[] t) {
        if (ratio <= 0.0) return 0.0;
        if (ratio >= t[t.length - 1]) return 100.0;
        double prevR = 0.0;
        for (int i = 0; i < t.length; i++) {
            if (ratio < t[i]) {
                double frac = (ratio - prevR) / (t[i] - prevR);
                return TIER_SCORE_ANCHORS[i] + frac * (TIER_SCORE_ANCHORS[i + 1] - TIER_SCORE_ANCHORS[i]);
            }
            prevR = t[i];
        }
        return 100.0;
    }

    private static String overallTierForScore(int score) {
        if (score >= 95) return "WORLD_CLASS";
        if (score >= 82) return "ELITE";
        if (score >= 65) return "ADVANCED";
        if (score >= 40) return "INTERMEDIATE";
        if (score >= 18) return "BEGINNER";
        return "NOVICE";
    }

    /** Official IPF DOTS score formula (clamped to valid polynomial domain 40..210 kg). */
    public static double computeDotsScore(double powerTotalKg, double bodyWeightKg) {
        if (powerTotalKg <= 0 || bodyWeightKg <= 0) return 0.0;
        double bw = Math.max(40.0, Math.min(210.0, bodyWeightKg));
        double bw2 = bw * bw;
        double bw3 = bw2 * bw;
        double bw4 = bw3 * bw;
        double denom = -0.0000010930 * bw4
                + 0.0007391293 * bw3
                - 0.1918759221 * bw2
                + 24.0900756 * bw
                - 307.75076;
        if (denom <= 0) return 0.0;
        return round1((powerTotalKg * 500.0) / denom);
    }

    private static double round1(double v) {
        return Math.round(v * 10.0) / 10.0;
    }

    private static double round2(double v) {
        return Math.round(v * 100.0) / 100.0;
    }
}
