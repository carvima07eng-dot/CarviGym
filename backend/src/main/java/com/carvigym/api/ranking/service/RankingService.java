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
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.event.EventListener;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.ArrayList;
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

        for (MuscleGroup mg : muscleGroups) {
            Double best1RM = workoutSetRepository.findBest1RMByUserAndMuscleGroup(userId, mg);
            if (best1RM == null) best1RM = 0.0;

            Double monthlyVolume = workoutSetRepository.findMonthlyVolumeByUserAndMuscleGroup(
                    userId, mg, monthStart, monthEnd);
            if (monthlyVolume == null) monthlyVolume = 0.0;

            int daysTrainedThisMonth = workoutSetRepository.countDistinctDaysByUserAndMuscleGroup(
                    userId, mg, monthStart, monthEnd);

            Double p99Best1RM = workoutSetRepository.findGlobalBest1RMByMuscleGroup(mg);
            if (p99Best1RM == null || p99Best1RM == 0.0) p99Best1RM = best1RM > 0 ? best1RM : 100.0;

            Double p99Volume = workoutSetRepository.findGlobalMaxMonthlyVolumeByMuscleGroup(mg, monthStart, monthEnd);
            if (p99Volume == null || p99Volume == 0.0) p99Volume = monthlyVolume > 0 ? monthlyVolume : 10000.0;

            int rankPoints = RankCalculator.calculateRankPoints(best1RM, p99Best1RM, monthlyVolume, p99Volume, daysTrainedThisMonth);
            Rank rank = RankCalculator.getRankFromPoints(rankPoints);

            UserMuscleRank umr = rankRepository.findByUserIdAndMuscleGroup(userId, mg)
                    .orElse(UserMuscleRank.builder()
                            .user(userRepository.findById(userId).orElseThrow())
                            .muscleGroup(mg)
                            .build());

            umr.setRankPoints(rankPoints);
            umr.setCurrentRank(rank);
            umr.setBest1RM(best1RM);
            umr.setTotalVolume(monthlyVolume);

            rankRepository.save(umr);
        }
    }

    /**
     * Points are relative to the best lifter at the time they are computed, so everyone is
     * re-scored nightly; otherwise early users keep inflated points as others progress.
     */
    @Scheduled(cron = "0 30 3 * * *")
    @EventListener(ApplicationReadyEvent.class)
    @Transactional
    public void recalculateAllRanks() {
        Map<Long, List<MuscleGroup>> byUser = rankRepository.findAll().stream()
                .collect(Collectors.groupingBy(r -> r.getUser().getId(),
                        Collectors.mapping(UserMuscleRank::getMuscleGroup, Collectors.toList())));
        byUser.forEach(this::recalculateRanks);
        log.info("Rangos recalculados para {} usuarios", byUser.size());
    }

    public List<UserRankDTO> getMyRanks(Long userId) {
        List<UserMuscleRank> ranks = rankRepository.findByUserId(userId);
        return ranks.stream().map(this::toRankDTO).collect(Collectors.toList());
    }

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

    public List<LeaderboardDTO> getLeaderboard(MuscleGroup muscleGroup, int limit) {
        Page<UserMuscleRank> page = rankRepository.findByMuscleGroupOrderByRankPointsDesc(
                muscleGroup, PageRequest.of(0, limit));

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
