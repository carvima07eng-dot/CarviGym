package com.carvigym.api.gamification.service;

import com.carvigym.api.gamification.dto.BadgeDTO;
import com.carvigym.api.gamification.entity.Badge;
import com.carvigym.api.gamification.entity.BadgeCategory;
import com.carvigym.api.gamification.entity.UserBadge;
import com.carvigym.api.gamification.repository.BadgeRepository;
import com.carvigym.api.gamification.repository.StreakRepository;
import com.carvigym.api.gamification.repository.UserBadgeRepository;
import com.carvigym.api.ranking.entity.Rank;
import com.carvigym.api.ranking.entity.UserMuscleRank;
import com.carvigym.api.ranking.repository.UserMuscleRankRepository;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.workout.repository.WorkoutRepository;
import com.carvigym.api.workout.repository.WorkoutSetRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.boot.CommandLineRunner;
import org.springframework.core.annotation.Order;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
@Slf4j
@Order(2)
public class BadgeService implements CommandLineRunner {

    private final BadgeRepository badgeRepository;
    private final UserBadgeRepository userBadgeRepository;
    private final WorkoutRepository workoutRepository;
    private final WorkoutSetRepository workoutSetRepository;
    private final StreakRepository streakRepository;
    private final UserMuscleRankRepository rankRepository;
    private final UserRepository userRepository;

    @Override
    public void run(String... args) {
        if (badgeRepository.count() > 0) return;
        seedBadges();
    }

    public List<BadgeDTO> getAllBadges(Long userId) {
        List<Badge> allBadges = badgeRepository.findAll();
        Map<Long, LocalDateTime> unlocked = userBadgeRepository.findByUserId(userId).stream()
                .collect(Collectors.toMap(ub -> ub.getBadge().getId(), UserBadge::getUnlockedAt));

        return allBadges.stream()
                .map(b -> BadgeDTO.builder()
                        .id(b.getId())
                        .code(b.getCode())
                        .name(b.getName())
                        .description(b.getDescription())
                        .iconUrl(b.getIconUrl())
                        .category(b.getCategory().name())
                        .unlocked(unlocked.containsKey(b.getId()))
                        .unlockedAt(unlocked.get(b.getId()))
                        .build())
                .collect(Collectors.toList());
    }

    public List<BadgeDTO> getUserBadges(Long userId) {
        return userBadgeRepository.findByUserId(userId).stream()
                .map(ub -> BadgeDTO.builder()
                        .id(ub.getBadge().getId())
                        .code(ub.getBadge().getCode())
                        .name(ub.getBadge().getName())
                        .description(ub.getBadge().getDescription())
                        .iconUrl(ub.getBadge().getIconUrl())
                        .category(ub.getBadge().getCategory().name())
                        .unlocked(true)
                        .unlockedAt(ub.getUnlockedAt())
                        .build())
                .collect(Collectors.toList());
    }

    @Transactional
    public List<BadgeDTO> checkAndAwardBadges(Long userId) {
        User user = userRepository.findById(userId).orElseThrow();
        List<BadgeDTO> newBadges = new ArrayList<>();

        long totalWorkouts = workoutRepository.countCompletedByUserId(userId);
        int currentStreak = streakRepository.findByUserId(userId)
                .map(s -> s.getCurrentStreak()).orElse(0);
        List<UserMuscleRank> ranks = rankRepository.findByUserId(userId);

        List<Badge> allBadges = badgeRepository.findAll();
        for (Badge badge : allBadges) {
            if (userBadgeRepository.existsByUserIdAndBadgeId(userId, badge.getId())) continue;

            boolean earned = checkBadgeCondition(badge, userId, totalWorkouts, currentStreak, ranks);
            if (earned) {
                UserBadge ub = UserBadge.builder()
                        .user(user)
                        .badge(badge)
                        .unlockedAt(LocalDateTime.now())
                        .build();
                userBadgeRepository.save(ub);

                newBadges.add(BadgeDTO.builder()
                        .id(badge.getId())
                        .code(badge.getCode())
                        .name(badge.getName())
                        .description(badge.getDescription())
                        .category(badge.getCategory().name())
                        .unlocked(true)
                        .unlockedAt(ub.getUnlockedAt())
                        .build());
            }
        }

        return newBadges;
    }

    private boolean checkBadgeCondition(Badge badge, Long userId, long totalWorkouts,
                                         int currentStreak, List<UserMuscleRank> ranks) {
        String type = badge.getConditionType();
        String value = badge.getConditionValue();

        switch (type) {
            case "total_workouts":
                return totalWorkouts >= Long.parseLong(value);
            case "streak_days":
                return currentStreak >= Integer.parseInt(value);
            case "max_rank":
                Rank targetRank = Rank.valueOf(value);
                return ranks.stream().anyMatch(r -> r.getCurrentRank().ordinal() >= targetRank.ordinal());
            case "max_weight_any":
                Double maxWeight = workoutSetRepository.findMaxWeightByUser(userId);
                return maxWeight != null && maxWeight >= Double.parseDouble(value);
            default:
                return false;
        }
    }

    private void seedBadges() {
        log.info("Sembrando badges por defecto...");
        List<Badge> badges = new ArrayList<>();

        // STRENGTH
        badges.add(badge("centurion", "Centurión", "Levanta 100kg en cualquier ejercicio", BadgeCategory.STRENGTH, "max_weight_any", "100"));
        badges.add(badge("doble_centurion", "Doble Centurión", "Levanta 200kg en cualquier ejercicio", BadgeCategory.STRENGTH, "max_weight_any", "200"));
        badges.add(badge("rank_bronze", "Bronce", "Alcanza el rango Bronce en cualquier grupo muscular", BadgeCategory.STRENGTH, "max_rank", "BRONZE_2"));
        badges.add(badge("rank_silver", "Plata", "Alcanza el rango Plata en cualquier grupo muscular", BadgeCategory.STRENGTH, "max_rank", "SILVER_1"));
        badges.add(badge("rank_gold", "Oro", "Alcanza el rango Oro en cualquier grupo muscular", BadgeCategory.STRENGTH, "max_rank", "GOLD_1"));
        badges.add(badge("rank_platinum", "Platino", "Alcanza el rango Platino en cualquier grupo muscular", BadgeCategory.STRENGTH, "max_rank", "PLATINUM_1"));
        badges.add(badge("rank_diamond", "Diamante", "Alcanza el rango Diamante en cualquier grupo muscular", BadgeCategory.STRENGTH, "max_rank", "DIAMOND"));
        badges.add(badge("rank_elite", "Élite", "Alcanza el rango Élite en cualquier grupo muscular", BadgeCategory.STRENGTH, "max_rank", "ELITE"));

        // CONSISTENCY
        badges.add(badge("primera_semana", "Primera Semana", "Mantén una racha de 7 días", BadgeCategory.CONSISTENCY, "streak_days", "7"));
        badges.add(badge("mes_de_hierro", "Mes de Hierro", "Mantén una racha de 30 días", BadgeCategory.CONSISTENCY, "streak_days", "30"));
        badges.add(badge("trimestre_imparable", "Trimestre Imparable", "Mantén una racha de 90 días", BadgeCategory.CONSISTENCY, "streak_days", "90"));
        badges.add(badge("guerrero_del_ano", "Guerrero del Año", "Mantén una racha de 365 días", BadgeCategory.CONSISTENCY, "streak_days", "365"));
        badges.add(badge("100_workouts", "100 Workouts", "Completa 100 entrenamientos", BadgeCategory.CONSISTENCY, "total_workouts", "100"));
        badges.add(badge("500_workouts", "500 Workouts", "Completa 500 entrenamientos", BadgeCategory.CONSISTENCY, "total_workouts", "500"));

        // SPECIAL
        badges.add(badge("primer_entrenamiento", "Primer Entrenamiento", "Completa tu primer workout", BadgeCategory.SPECIAL, "total_workouts", "1"));
        badges.add(badge("diez_workouts", "Dedicado", "Completa 10 entrenamientos", BadgeCategory.SPECIAL, "total_workouts", "10"));
        badges.add(badge("cincuenta_workouts", "Veterano", "Completa 50 entrenamientos", BadgeCategory.SPECIAL, "total_workouts", "50"));

        badgeRepository.saveAll(badges);
        log.info("Se sembraron {} badges", badges.size());
    }

    private Badge badge(String code, String name, String description, BadgeCategory category,
                        String conditionType, String conditionValue) {
        return Badge.builder()
                .code(code)
                .name(name)
                .description(description)
                .category(category)
                .conditionType(conditionType)
                .conditionValue(conditionValue)
                .build();
    }
}
