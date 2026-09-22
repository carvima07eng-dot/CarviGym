package com.carvigym.api.gamification.service;

import com.carvigym.api.gamification.dto.StreakDTO;
import com.carvigym.api.gamification.entity.Streak;
import com.carvigym.api.gamification.repository.StreakRepository;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.util.List;

@Service
@RequiredArgsConstructor
@Slf4j
public class StreakService {

    private final StreakRepository streakRepository;
    private final UserRepository userRepository;

    public StreakDTO getStreak(Long userId) {
        Streak streak = streakRepository.findByUserId(userId)
                .orElse(Streak.builder().currentStreak(0).longestStreak(0).multiplier(1.0).build());
        return toDTO(streak);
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
        if (yesterday.equals(streak.getLastWorkoutDate()) || streak.getLastWorkoutDate() == null) {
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
        LocalDate yesterday = LocalDate.now().minusDays(1);
        List<Streak> brokenStreaks = streakRepository.findBrokenStreaks(yesterday);

        for (Streak streak : brokenStreaks) {
            streak.setCurrentStreak(0);
            streak.setMultiplier(1.0);
        }

        if (!brokenStreaks.isEmpty()) {
            streakRepository.saveAll(brokenStreaks);
            log.info("Se resetearon {} rachas rotas", brokenStreaks.size());
        }
    }

    private StreakDTO toDTO(Streak streak) {
        return StreakDTO.builder()
                .currentStreak(streak.getCurrentStreak())
                .longestStreak(streak.getLongestStreak())
                .lastWorkoutDate(streak.getLastWorkoutDate())
                .multiplier(streak.getMultiplier())
                .build();
    }
}
