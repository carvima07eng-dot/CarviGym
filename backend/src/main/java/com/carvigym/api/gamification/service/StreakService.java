package com.carvigym.api.gamification.service;

import com.carvigym.api.gamification.dto.StreakDTO;
import com.carvigym.api.gamification.entity.Streak;
import com.carvigym.api.gamification.repository.StreakRepository;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.wellness.entity.DailyWellnessLog;
import com.carvigym.api.wellness.repository.DailyWellnessLogRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.util.*;

@Service
@RequiredArgsConstructor
@Slf4j
public class StreakService {

    private static final int MAX_WELLNESS_FREEZE_GAP_DAYS = 3;

    private final StreakRepository streakRepository;
    private final UserRepository userRepository;
    private final DailyWellnessLogRepository wellnessLogRepository;

    @Transactional(readOnly = true)
    public StreakDTO getStreak(Long userId) {
        Streak streak = streakRepository.findByUserId(userId)
                .orElse(Streak.builder().currentStreak(0).longestStreak(0).multiplier(1.0).build());
        User user = userRepository.findById(userId).orElse(null);
        return toDTO(streak, user, LocalDate.now());
    }

    /** Batch-loads streaks for a collection of users to avoid N+1 queries on rosters and dashboards. */
    @Transactional(readOnly = true)
    public Map<Long, StreakDTO> getStreaks(Collection<Long> userIds) {
        if (userIds == null || userIds.isEmpty()) return Map.of();
        LocalDate today = LocalDate.now();
        List<Streak> streaks = streakRepository.findByUserIdIn(userIds);
        Map<Long, List<DailyWellnessLog>> recentWellnessByUser = new HashMap<>();
        for (DailyWellnessLog w : wellnessLogRepository.findByUserIdInAndLogDateBetween(
                userIds, today.minusDays(MAX_WELLNESS_FREEZE_GAP_DAYS), today.minusDays(1))) {
            recentWellnessByUser.computeIfAbsent(w.getUser().getId(), k -> new ArrayList<>()).add(w);
        }

        Map<Long, StreakDTO> result = new HashMap<>();
        for (Streak s : streaks) {
            User owner = s.getUser();
            if (owner == null) continue;
            result.put(owner.getId(), toDTO(s, owner, today, recentWellnessByUser.getOrDefault(owner.getId(), List.of())));
        }
        for (Long uid : userIds) {
            result.putIfAbsent(uid, StreakDTO.builder()
                    .currentStreak(0).longestStreak(0).multiplier(1.0).frozenByWellness(false).build());
        }
        return result;
    }

    @Transactional
    public void updateStreak(Long userId) {
        User user = userRepository.findById(userId).orElseThrow();
        LocalDate today = LocalDate.now();

        Streak streak = streakRepository.findByUserId(userId)
                .orElse(Streak.builder().user(user).currentStreak(0).longestStreak(0).multiplier(1.0).build());

        if (today.equals(streak.getLastWorkoutDate())) {
            return;
        }

        LocalDate yesterday = today.minusDays(1);
        boolean shielded = isShielded(streak.getLastWorkoutDate(),
                user.getDeloadShieldLastUsed(), user.getDeloadShieldUntil(), today);
        boolean wellnessFrozen = !shielded && isFrozenByWellnessHabits(userId, streak.getLastWorkoutDate(), today);
        if (yesterday.equals(streak.getLastWorkoutDate()) || streak.getLastWorkoutDate() == null
                || shielded || wellnessFrozen) {
            streak.setCurrentStreak(streak.getCurrentStreak() + 1);
        } else {
            streak.setCurrentStreak(1);
        }

        if (streak.getCurrentStreak() > streak.getLongestStreak()) {
            streak.setLongestStreak(streak.getCurrentStreak());
        }

        double multiplier = 1.0 + (streak.getCurrentStreak() / 7) * 0.1;
        streak.setMultiplier(Math.min(multiplier, 2.0));
        streak.setLastWorkoutDate(today);

        streakRepository.save(streak);
    }

    @Scheduled(cron = "0 5 0 * * *")
    @Transactional
    public void checkBrokenStreaks() {
        LocalDate today = LocalDate.now();
        LocalDate yesterday = today.minusDays(1);
        List<Streak> brokenStreaks = streakRepository.findBrokenStreaks(yesterday);
        if (brokenStreaks.isEmpty()) {
            return;
        }

        // Batch-load recent wellness logs for all candidate users (eliminating N+1 query loop!)
        List<Long> wellnessCandidateUserIds = new ArrayList<>();
        for (Streak streak : brokenStreaks) {
            User owner = streak.getUser();
            if (owner == null || streak.getLastWorkoutDate() == null) continue;
            if (isShielded(streak.getLastWorkoutDate(), owner.getDeloadShieldLastUsed(), owner.getDeloadShieldUntil(), today)) {
                continue;
            }
            long gapDays = ChronoUnit.DAYS.between(streak.getLastWorkoutDate(), today) - 1;
            if (gapDays >= 1 && gapDays <= MAX_WELLNESS_FREEZE_GAP_DAYS) {
                wellnessCandidateUserIds.add(owner.getId());
            }
        }
        Map<Long, List<DailyWellnessLog>> recentWellnessByUser = new HashMap<>();
        if (!wellnessCandidateUserIds.isEmpty()) {
            for (DailyWellnessLog w : wellnessLogRepository.findByUserIdInAndLogDateBetween(
                    wellnessCandidateUserIds, today.minusDays(MAX_WELLNESS_FREEZE_GAP_DAYS), yesterday)) {
                recentWellnessByUser.computeIfAbsent(w.getUser().getId(), k -> new ArrayList<>()).add(w);
            }
        }

        List<Streak> toReset = new ArrayList<>();
        for (Streak streak : brokenStreaks) {
            User owner = streak.getUser();
            if (owner != null) {
                if (isShielded(streak.getLastWorkoutDate(),
                        owner.getDeloadShieldLastUsed(), owner.getDeloadShieldUntil(), today)) {
                    continue;
                }
                if (streak.getLastWorkoutDate() != null) {
                    long gapDays = ChronoUnit.DAYS.between(streak.getLastWorkoutDate(), today) - 1;
                    if (gapDays >= 1 && gapDays <= MAX_WELLNESS_FREEZE_GAP_DAYS
                            && coversGapWithWellness(
                                    recentWellnessByUser.getOrDefault(owner.getId(), List.of()),
                                    streak.getLastWorkoutDate().plusDays(1),
                                    yesterday)) {
                        continue;
                    }
                }
            }
            streak.setCurrentStreak(0);
            streak.setMultiplier(1.0);
            toReset.add(streak);
        }

        if (!toReset.isEmpty()) {
            streakRepository.saveAll(toReset);
            log.info("Se resetearon {} rachas rotas", toReset.size());
        }
    }

    /** True if a daily wellness log completes at least 2 of the 3 core wellness habits. */
    public static boolean meetsWellnessFreezeHabits(DailyWellnessLog log) {
        if (log == null) return false;
        int completed = 0;
        if (Boolean.TRUE.equals(log.getWellbeingCheckInLogged())) completed++;
        if (log.getWaterTargetMl() != null && log.getWaterTargetMl() > 0
                && log.getWaterMl() != null && log.getWaterMl() >= log.getWaterTargetMl()) {
            completed++;
        }
        boolean hitProtein = log.getProteinTargetG() != null && log.getProteinTargetG() > 0
                && log.getProteinG() != null && log.getProteinG() >= log.getProteinTargetG();
        boolean hitSteps = log.getSteps() != null && log.getSteps() >= 8000;
        if (hitProtein || hitSteps) completed++;
        return completed >= 2;
    }

    private boolean isFrozenByWellnessHabits(Long userId, LocalDate lastWorkoutDate, LocalDate today) {
        if (userId == null || lastWorkoutDate == null) return false;
        long gapDays = ChronoUnit.DAYS.between(lastWorkoutDate, today) - 1;
        if (gapDays <= 0 || gapDays > MAX_WELLNESS_FREEZE_GAP_DAYS) return false;
        LocalDate gapStart = lastWorkoutDate.plusDays(1);
        LocalDate gapEnd = today.minusDays(1);
        List<DailyWellnessLog> logs = wellnessLogRepository
                .findByUserIdAndLogDateBetweenOrderByLogDateAsc(userId, gapStart, gapEnd);
        return coversGapWithWellness(logs, gapStart, gapEnd);
    }

    private static boolean coversGapWithWellness(List<DailyWellnessLog> logs, LocalDate gapStart, LocalDate gapEnd) {
        Set<LocalDate> frozenDates = new HashSet<>();
        for (DailyWellnessLog l : logs) {
            if (meetsWellnessFreezeHabits(l)) {
                frozenDates.add(l.getLogDate());
            }
        }
        for (LocalDate d = gapStart; !d.isAfter(gapEnd); d = d.plusDays(1)) {
            if (!frozenDates.contains(d)) return false;
        }
        return true;
    }

    static boolean isShielded(LocalDate lastWorkoutDate, LocalDate shieldStart,
                              LocalDate shieldUntil, LocalDate today) {
        if (lastWorkoutDate == null || shieldStart == null || shieldUntil == null) {
            return false;
        }
        boolean withinShieldWindow = !today.minusDays(1).isAfter(shieldUntil);
        boolean activeWhenShieldStarted = !lastWorkoutDate.isBefore(shieldStart.minusDays(1));
        return withinShieldWindow && activeWhenShieldStarted;
    }

    private StreakDTO toDTO(Streak streak, User user, LocalDate today) {
        List<DailyWellnessLog> recent = List.of();
        if (user != null && streak.getLastWorkoutDate() != null
                && streak.getLastWorkoutDate().isBefore(today.minusDays(1))) {
            long gapDays = ChronoUnit.DAYS.between(streak.getLastWorkoutDate(), today) - 1;
            if (gapDays >= 1 && gapDays <= MAX_WELLNESS_FREEZE_GAP_DAYS) {
                recent = wellnessLogRepository.findByUserIdAndLogDateBetweenOrderByLogDateAsc(
                        user.getId(), streak.getLastWorkoutDate().plusDays(1), today.minusDays(1));
            }
        }
        return toDTO(streak, user, today, recent);
    }

    private StreakDTO toDTO(Streak streak, User user, LocalDate today, List<DailyWellnessLog> recentWellness) {
        boolean shielded = user != null && isShielded(streak.getLastWorkoutDate(),
                user.getDeloadShieldLastUsed(), user.getDeloadShieldUntil(), today);
        boolean wellnessFrozen = false;
        if (!shielded && user != null && streak.getLastWorkoutDate() != null
                && streak.getLastWorkoutDate().isBefore(today.minusDays(1))) {
            long gapDays = ChronoUnit.DAYS.between(streak.getLastWorkoutDate(), today) - 1;
            if (gapDays >= 1 && gapDays <= MAX_WELLNESS_FREEZE_GAP_DAYS) {
                wellnessFrozen = coversGapWithWellness(
                        recentWellness, streak.getLastWorkoutDate().plusDays(1), today.minusDays(1));
            }
        }
        boolean broken = streak.getLastWorkoutDate() != null
                && streak.getLastWorkoutDate().isBefore(today.minusDays(1))
                && !shielded && !wellnessFrozen;
        return StreakDTO.builder()
                .currentStreak(broken ? 0 : streak.getCurrentStreak())
                .longestStreak(streak.getLongestStreak())
                .lastWorkoutDate(streak.getLastWorkoutDate())
                .multiplier(broken ? 1.0 : streak.getMultiplier())
                .frozenByWellness(!broken && wellnessFrozen)
                .build();
    }
}
