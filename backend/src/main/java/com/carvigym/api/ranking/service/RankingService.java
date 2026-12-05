package com.carvigym.api.ranking.service;

import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.common.util.RankCalculator;
import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.ranking.dto.LeaderboardDTO;
import com.carvigym.api.ranking.dto.UserRankDTO;
import com.carvigym.api.ranking.entity.Rank;
import com.carvigym.api.ranking.entity.UserMuscleRank;
import com.carvigym.api.ranking.repository.UserMuscleRankRepository;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.workout.repository.WorkoutSetRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.YearMonth;
import java.util.*;
import java.util.concurrent.ConcurrentHashMap;
import java.util.stream.Collectors;

@Slf4j
@Service
@RequiredArgsConstructor
public class RankingService {

    private static final long BENCHMARK_CACHE_TTL_MS = 5 * 60 * 1000L;

    private record CachedBenchmark(double ref1RM, double refVolume, YearMonth month, long cachedAtMs) {}
    private record UserMuscleKey(Long userId, MuscleGroup muscleGroup) {}
    private record MonthlyMetrics(double volume, int distinctDays) {}

    private final ConcurrentHashMap<MuscleGroup, CachedBenchmark> benchmarkCache = new ConcurrentHashMap<>();

    private final UserMuscleRankRepository rankRepository;
    private final WorkoutSetRepository workoutSetRepository;
    private final UserRepository userRepository;

    @Transactional
    public void recalculateRanks(Long userId, List<MuscleGroup> muscleGroups) {
        if (muscleGroups == null || muscleGroups.isEmpty()) {
            return;
        }
        // Deterministic ordering by Enum::name eliminates AB-BA deadlocks against nightly recalculateAllRanks
        List<MuscleGroup> ordered = muscleGroups.stream()
                .filter(Objects::nonNull)
                .distinct()
                .sorted(Comparator.comparing(Enum::name))
                .toList();

        LocalDate now = LocalDate.now();
        YearMonth currentMonth = YearMonth.from(now);
        LocalDateTime monthStart = now.withDayOfMonth(1).atStartOfDay();
        LocalDateTime monthEnd = now.plusMonths(1).withDayOfMonth(1).atStartOfDay();
        long nowMs = System.currentTimeMillis();

        Map<MuscleGroup, Double> global1RMs = new EnumMap<>(MuscleGroup.class);
        Map<MuscleGroup, Double> globalVolumes = new EnumMap<>(MuscleGroup.class);
        for (MuscleGroup mg : ordered) {
            CachedBenchmark cached = benchmarkCache.get(mg);
            if (cached != null
                    && cached.month().equals(currentMonth)
                    && (nowMs - cached.cachedAtMs()) < BENCHMARK_CACHE_TTL_MS) {
                global1RMs.put(mg, cached.ref1RM());
                globalVolumes.put(mg, cached.refVolume());
            } else {
                double r1 = resolveRef1RM(mg, workoutSetRepository.findGlobalBest1RMByMuscleGroup(mg));
                double rVol = resolveRefVolume(mg,
                        workoutSetRepository.findGlobalMaxMonthlyVolumeByMuscleGroup(mg, monthStart, monthEnd));
                benchmarkCache.put(mg, new CachedBenchmark(r1, rVol, currentMonth, nowMs));
                global1RMs.put(mg, r1);
                globalVolumes.put(mg, rVol);
            }
        }
        recalculateRanksWithBenchmarks(userId, ordered, monthStart, monthEnd, global1RMs, globalVolumes);
    }

    private void recalculateRanksWithBenchmarks(Long userId,
                                                List<MuscleGroup> orderedMuscleGroups,
                                                LocalDateTime monthStart,
                                                LocalDateTime monthEnd,
                                                Map<MuscleGroup, Double> ref1RMs,
                                                Map<MuscleGroup, Double> refVolumes) {
        User cachedUser = null;
        for (MuscleGroup mg : orderedMuscleGroups) {
            Double best1RM = workoutSetRepository.findBest1RMByUserAndMuscleGroup(userId, mg);
            if (best1RM == null) best1RM = 0.0;

            Double monthlyVolume = workoutSetRepository.findMonthlyVolumeByUserAndMuscleGroup(
                    userId, mg, monthStart, monthEnd);
            if (monthlyVolume == null) monthlyVolume = 0.0;

            int daysTrainedThisMonth = workoutSetRepository.countDistinctDaysByUserAndMuscleGroup(
                    userId, mg, monthStart, monthEnd);

            double p99Best1RM = Math.min(maxRealistic1RM(mg), Math.max(ref1RMs.getOrDefault(mg, baseline1RM(mg)), best1RM));
            double p99Volume = Math.min(maxRealisticMonthlyVolume(mg), Math.max(refVolumes.getOrDefault(mg, baselineMonthlyVolume(mg)), monthlyVolume));

            int rankPoints = RankCalculator.calculateRankPoints(best1RM, p99Best1RM, monthlyVolume, p99Volume, daysTrainedThisMonth);
            Rank rank = RankCalculator.getRankFromPoints(rankPoints);

            UserMuscleRank umr = rankRepository.findByUserIdAndMuscleGroupForUpdate(userId, mg).orElse(null);
            if (umr == null) {
                if (cachedUser == null) {
                    cachedUser = userRepository.findById(userId)
                            .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));
                }
                umr = UserMuscleRank.builder()
                        .user(cachedUser)
                        .muscleGroup(mg)
                        .build();
            }

            umr.setRankPoints(rankPoints);
            umr.setCurrentRank(rank);
            umr.setBest1RM(best1RM);
            umr.setTotalVolume(monthlyVolume);

            rankRepository.save(umr);
        }
    }

    private static double resolveRef1RM(MuscleGroup mg, Double globalBest) {
        double baseline = baseline1RM(mg);
        if (globalBest == null || globalBest <= baseline) {
            return baseline;
        }
        return Math.min(globalBest, maxRealistic1RM(mg));
    }

    private static double resolveRefVolume(MuscleGroup mg, Double globalVol) {
        double baseline = baselineMonthlyVolume(mg);
        if (globalVol == null || globalVol <= baseline) {
            return baseline;
        }
        return Math.min(globalVol, maxRealisticMonthlyVolume(mg));
    }

    /** Realistic elite reference floors so solo/local servers also progress naturally Bronze -> Elite. */
    private static double baseline1RM(MuscleGroup mg) {
        return switch (mg) {
            case QUADRICEPS, HAMSTRINGS, GLUTES -> 220.0;
            case CHEST, BACK, LATS -> 160.0;
            case SHOULDERS, TRAPS -> 110.0;
            default -> 80.0;
        };
    }

    private static double baselineMonthlyVolume(MuscleGroup mg) {
        return switch (mg) {
            case QUADRICEPS, HAMSTRINGS, GLUTES -> 60000.0;
            case CHEST, BACK, LATS -> 45000.0;
            case SHOULDERS, TRAPS -> 25000.0;
            default -> 18000.0;
        };
    }

    /** Hard ceiling caps preventing a single forged/outlier set from poisoning everyone else's P99 reference. */
    static double maxRealistic1RM(MuscleGroup mg) {
        return switch (mg) {
            case QUADRICEPS, HAMSTRINGS, GLUTES -> 400.0;
            case CHEST, BACK, LATS -> 280.0;
            case SHOULDERS, TRAPS -> 200.0;
            default -> 150.0;
        };
    }

    static double maxRealisticMonthlyVolume(MuscleGroup mg) {
        return switch (mg) {
            case QUADRICEPS, HAMSTRINGS, GLUTES -> 200_000.0;
            case CHEST, BACK, LATS -> 150_000.0;
            case SHOULDERS, TRAPS -> 90_000.0;
            default -> 70_000.0;
        };
    }

    /**
     * Points are relative to the best lifter at the time they are computed, so everyone is
     * re-scored nightly using 3 bulk aggregation queries and deterministic (userId, muscleGroup.name()) order
     * to prevent N+1 storms and deadlocks against concurrent finishWorkout calls.
     */
    @Scheduled(cron = "0 30 3 * * *")
    @Transactional
    public void recalculateAllRanks() {
        List<UserMuscleRank> all = rankRepository.findAllNonDemoOrderedForUpdate();
        if (all.isEmpty()) {
            return;
        }

        LocalDate now = LocalDate.now();
        YearMonth currentMonth = YearMonth.from(now);
        LocalDateTime monthStart = now.withDayOfMonth(1).atStartOfDay();
        LocalDateTime monthEnd = now.plusMonths(1).withDayOfMonth(1).atStartOfDay();
        long nowMs = System.currentTimeMillis();

        // Bulk aggregation 1: best 1RM per (user, muscle) + global max per muscle
        Map<UserMuscleKey, Double> best1RmByKey = new HashMap<>();
        Map<MuscleGroup, Double> rawGlobal1Rm = new EnumMap<>(MuscleGroup.class);
        for (Object[] row : workoutSetRepository.findAllBest1RMByUserAndMuscleGroup()) {
            Long uid = (Long) row[0];
            MuscleGroup mg = (MuscleGroup) row[1];
            double best = row[2] != null ? ((Number) row[2]).doubleValue() : 0.0;
            best1RmByKey.put(new UserMuscleKey(uid, mg), best);
            rawGlobal1Rm.merge(mg, best, Math::max);
        }

        // Bulk aggregation 2: monthly volume & distinct training days per (user, muscle) + global max volume
        Map<UserMuscleKey, MonthlyMetrics> monthlyByKey = new HashMap<>();
        Map<MuscleGroup, Double> rawGlobalVol = new EnumMap<>(MuscleGroup.class);
        for (Object[] row : workoutSetRepository.findAllMonthlyVolumeAndDaysByUserAndMuscleGroup(monthStart, monthEnd)) {
            Long uid = (Long) row[0];
            MuscleGroup mg = (MuscleGroup) row[1];
            double vol = row[2] != null ? ((Number) row[2]).doubleValue() : 0.0;
            int days = row[3] != null ? ((Number) row[3]).intValue() : 0;
            monthlyByKey.put(new UserMuscleKey(uid, mg), new MonthlyMetrics(vol, days));
            rawGlobalVol.merge(mg, vol, Math::max);
        }

        Map<MuscleGroup, Double> ref1RMs = new EnumMap<>(MuscleGroup.class);
        Map<MuscleGroup, Double> refVolumes = new EnumMap<>(MuscleGroup.class);
        for (MuscleGroup mg : MuscleGroup.values()) {
            double r1 = resolveRef1RM(mg, rawGlobal1Rm.get(mg));
            double rVol = resolveRefVolume(mg, rawGlobalVol.get(mg));
            ref1RMs.put(mg, r1);
            refVolumes.put(mg, rVol);
            benchmarkCache.put(mg, new CachedBenchmark(r1, rVol, currentMonth, nowMs));
        }

        // Deterministic sort by (userId ASC, muscleGroup.name() ASC) matching recalculateRanks lock order
        List<UserMuscleRank> sorted = new ArrayList<>(all);
        sorted.sort(Comparator.comparing((UserMuscleRank r) -> r.getUser().getId())
                .thenComparing(r -> r.getMuscleGroup().name()));

        Set<Long> updatedUsers = new HashSet<>();
        for (UserMuscleRank umr : sorted) {
            Long uid = umr.getUser().getId();
            MuscleGroup mg = umr.getMuscleGroup();
            UserMuscleKey key = new UserMuscleKey(uid, mg);

            double best1RM = best1RmByKey.getOrDefault(key, 0.0);
            MonthlyMetrics monthly = monthlyByKey.getOrDefault(key, new MonthlyMetrics(0.0, 0));

            double p99Best1RM = Math.min(maxRealistic1RM(mg), Math.max(ref1RMs.getOrDefault(mg, baseline1RM(mg)), best1RM));
            double p99Volume = Math.min(maxRealisticMonthlyVolume(mg), Math.max(refVolumes.getOrDefault(mg, baselineMonthlyVolume(mg)), monthly.volume()));

            int rankPoints = RankCalculator.calculateRankPoints(
                    best1RM, p99Best1RM, monthly.volume(), p99Volume, monthly.distinctDays());
            Rank rank = RankCalculator.getRankFromPoints(rankPoints);

            umr.setRankPoints(rankPoints);
            umr.setCurrentRank(rank);
            umr.setBest1RM(best1RM);
            umr.setTotalVolume(monthly.volume());
            updatedUsers.add(uid);
        }

        rankRepository.saveAll(sorted);
        log.info("Rangos recalculados en lote para {} usuarios ({} filas)", updatedUsers.size(), sorted.size());
    }

    @Transactional(readOnly = true)
    public List<UserRankDTO> getMyRanks(Long userId) {
        List<UserMuscleRank> ranks = rankRepository.findByUserId(userId);
        return ranks.stream().map(this::toRankDTO).collect(Collectors.toList());
    }

    @Transactional(readOnly = true)
    public UserRankDTO getMyRankForMuscleGroup(Long userId, MuscleGroup muscleGroup) {
        UserMuscleRank rank = rankRepository.findByUserIdAndMuscleGroup(userId, muscleGroup)
                .orElse(UserMuscleRank.builder()
                        .muscleGroup(muscleGroup)
                        .currentRank(Rank.BRONZE_1)
                        .rankPoints(0)
                        .best1RM(0.0)
                        .totalVolume(0.0)
                        .build());
        return toRankDTO(rank);
    }

    @Transactional(readOnly = true)
    public List<LeaderboardDTO> getLeaderboard(MuscleGroup muscleGroup, int limit) {
        int safeLimit = Math.min(Math.max(1, limit), 100);
        Page<UserMuscleRank> page = rankRepository.findByMuscleGroupOrderByRankPointsDesc(
                muscleGroup, PageRequest.of(0, safeLimit));

        List<LeaderboardDTO> result = new ArrayList<>();
        int pos = 1;
        for (UserMuscleRank umr : page.getContent()) {
            User user = umr.getUser();
            result.add(LeaderboardDTO.builder()
                    .position(pos++)
                    .userId(user.getId())
                    .username(user.getUsername())
                    .displayName(user.getDisplayName())
                    .profileImageUrl(user.getProfileImageUrl())
                    .currentRank(umr.getCurrentRank().name())
                    .rankPoints(umr.getRankPoints())
                    .best1RM(umr.getBest1RM())
                    .build());
        }
        return result;
    }

    @Transactional(readOnly = true)
    public List<LeaderboardDTO> getFriendsLeaderboard(MuscleGroup muscleGroup, List<Long> friendIds, Long userId) {
        List<Long> allIds = new ArrayList<>(friendIds);
        if (!allIds.contains(userId)) allIds.add(userId);

        List<UserMuscleRank> ranks = rankRepository.findByUserIdInAndMuscleGroupOrderByRankPointsDesc(allIds, muscleGroup);

        List<LeaderboardDTO> result = new ArrayList<>();
        int pos = 1;
        for (UserMuscleRank umr : ranks) {
            User user = umr.getUser();
            result.add(LeaderboardDTO.builder()
                    .position(pos++)
                    .userId(user.getId())
                    .username(user.getUsername())
                    .displayName(user.getDisplayName())
                    .profileImageUrl(user.getProfileImageUrl())
                    .currentRank(umr.getCurrentRank().name())
                    .rankPoints(umr.getRankPoints())
                    .best1RM(umr.getBest1RM())
                    .build());
        }
        return result;
    }

    @Transactional(readOnly = true)
    public List<UserRankDTO> compareRanks(Long userId1, Long userId2) {
        if (!userRepository.existsById(userId2)) {
            throw new ResourceNotFoundException("Usuario no encontrado");
        }

        // The caller already has their own ranks from /rankings/me; return the opponent's.
        return getMyRanks(userId2);
    }

    private UserRankDTO toRankDTO(UserMuscleRank umr) {
        Rank current = umr.getCurrentRank();
        Rank[] allRanks = Rank.values();
        int currentIdx = current.ordinal();
        Integer nextRankPoints = null;
        double progress = 1.0;

        if (currentIdx < allRanks.length - 1) {
            Rank next = allRanks[currentIdx + 1];
            nextRankPoints = next.getMinPoints();
            int pointsInCurrentTier = umr.getRankPoints() - current.getMinPoints();
            int tierRange = next.getMinPoints() - current.getMinPoints();
            progress = tierRange > 0 ? (double) pointsInCurrentTier / tierRange : 1.0;
            progress = Math.min(Math.max(progress, 0.0), 1.0);
        }

        return UserRankDTO.builder()
                .muscleGroup(umr.getMuscleGroup().name())
                .currentRank(current.name())
                .rankPoints(umr.getRankPoints())
                .best1RM(umr.getBest1RM())
                .totalVolume(umr.getTotalVolume())
                .nextRankPoints(nextRankPoints)
                .progressToNextRank(progress)
                .build();
    }
}
