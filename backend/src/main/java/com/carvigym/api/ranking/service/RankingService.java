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
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.EnumMap;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

@Slf4j
@Service
@RequiredArgsConstructor
public class RankingService {

    private final UserMuscleRankRepository rankRepository;
    private final WorkoutSetRepository workoutSetRepository;
    private final UserRepository userRepository;

    @Transactional
    public void recalculateRanks(Long userId, List<MuscleGroup> muscleGroups) {
        LocalDate now = LocalDate.now();
        LocalDateTime monthStart = now.withDayOfMonth(1).atStartOfDay();
        LocalDateTime monthEnd = now.plusMonths(1).withDayOfMonth(1).atStartOfDay();

        Map<MuscleGroup, Double> global1RMs = new EnumMap<>(MuscleGroup.class);
        Map<MuscleGroup, Double> globalVolumes = new EnumMap<>(MuscleGroup.class);
        for (MuscleGroup mg : muscleGroups) {
            global1RMs.computeIfAbsent(mg, k -> resolveRef1RM(k, workoutSetRepository.findGlobalBest1RMByMuscleGroup(k)));
            globalVolumes.computeIfAbsent(mg, k -> resolveRefVolume(k,
                    workoutSetRepository.findGlobalMaxMonthlyVolumeByMuscleGroup(k, monthStart, monthEnd)));
        }
        recalculateRanksWithBenchmarks(userId, muscleGroups, monthStart, monthEnd, global1RMs, globalVolumes);
    }

    private void recalculateRanksWithBenchmarks(Long userId,
                                                List<MuscleGroup> muscleGroups,
                                                LocalDateTime monthStart,
                                                LocalDateTime monthEnd,
                                                Map<MuscleGroup, Double> ref1RMs,
                                                Map<MuscleGroup, Double> refVolumes) {
        User cachedUser = null;
        for (MuscleGroup mg : muscleGroups) {
            Double best1RM = workoutSetRepository.findBest1RMByUserAndMuscleGroup(userId, mg);
            if (best1RM == null) best1RM = 0.0;

            Double monthlyVolume = workoutSetRepository.findMonthlyVolumeByUserAndMuscleGroup(
                    userId, mg, monthStart, monthEnd);
            if (monthlyVolume == null) monthlyVolume = 0.0;

            int daysTrainedThisMonth = workoutSetRepository.countDistinctDaysByUserAndMuscleGroup(
                    userId, mg, monthStart, monthEnd);

            double p99Best1RM = Math.max(ref1RMs.getOrDefault(mg, baseline1RM(mg)), best1RM);
            double p99Volume = Math.max(refVolumes.getOrDefault(mg, baselineMonthlyVolume(mg)), monthlyVolume);

            int rankPoints = RankCalculator.calculateRankPoints(best1RM, p99Best1RM, monthlyVolume, p99Volume, daysTrainedThisMonth);
            Rank rank = RankCalculator.getRankFromPoints(rankPoints);

            UserMuscleRank umr = rankRepository.findByUserIdAndMuscleGroup(userId, mg).orElse(null);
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
        return globalBest != null && globalBest > baseline ? globalBest : baseline;
    }

    private static double resolveRefVolume(MuscleGroup mg, Double globalVol) {
        double baseline = baselineMonthlyVolume(mg);
        return globalVol != null && globalVol > baseline ? globalVol : baseline;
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

    /**
     * Points are relative to the best lifter at the time they are computed, so everyone is
     * re-scored nightly; otherwise early users keep inflated points as others progress.
     */
    @Scheduled(cron = "0 30 3 * * *")
    @Transactional
    public void recalculateAllRanks() {
        List<UserMuscleRank> all = rankRepository.findAll().stream()
                .filter(r -> !Boolean.TRUE.equals(r.getUser().getIsDemo()))
                .toList();
        if (all.isEmpty()) {
            return;
        }
        LocalDate now = LocalDate.now();
        LocalDateTime monthStart = now.withDayOfMonth(1).atStartOfDay();
        LocalDateTime monthEnd = now.plusMonths(1).withDayOfMonth(1).atStartOfDay();

        Map<Long, List<MuscleGroup>> byUser = all.stream()
                .collect(Collectors.groupingBy(r -> r.getUser().getId(),
                        Collectors.mapping(UserMuscleRank::getMuscleGroup, Collectors.toList())));

        Map<MuscleGroup, Double> ref1RMs = new EnumMap<>(MuscleGroup.class);
        Map<MuscleGroup, Double> refVolumes = new EnumMap<>(MuscleGroup.class);
        for (MuscleGroup mg : MuscleGroup.values()) {
            ref1RMs.put(mg, resolveRef1RM(mg, workoutSetRepository.findGlobalBest1RMByMuscleGroup(mg)));
            refVolumes.put(mg, resolveRefVolume(mg,
                    workoutSetRepository.findGlobalMaxMonthlyVolumeByMuscleGroup(mg, monthStart, monthEnd)));
        }

        byUser.forEach((uid, groups) ->
                recalculateRanksWithBenchmarks(uid, groups, monthStart, monthEnd, ref1RMs, refVolumes));
        log.info("Rangos recalculados para {} usuarios", byUser.size());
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
