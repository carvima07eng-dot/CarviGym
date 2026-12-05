package com.carvigym.api.gamification.service;

import com.carvigym.api.boss.repository.BossDamageLogRepository;
import com.carvigym.api.friends.repository.FriendshipRepository;
import com.carvigym.api.gamification.dto.BadgeDTO;
import com.carvigym.api.gamification.entity.Badge;
import com.carvigym.api.gamification.entity.BadgeCategory;
import com.carvigym.api.gamification.entity.Streak;
import com.carvigym.api.gamification.entity.UserBadge;
import com.carvigym.api.gamification.repository.BadgeRepository;
import com.carvigym.api.gamification.repository.StreakRepository;
import com.carvigym.api.gamification.repository.UserBadgeRepository;
import com.carvigym.api.progress.service.ProgressService;
import com.carvigym.api.ranking.entity.Rank;
import com.carvigym.api.ranking.entity.UserMuscleRank;
import com.carvigym.api.ranking.repository.UserMuscleRankRepository;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.wellness.repository.DailyWellnessLogRepository;
import com.carvigym.api.workout.repository.WorkoutRepository;
import com.carvigym.api.workout.repository.WorkoutSetRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.boot.CommandLineRunner;
import org.springframework.core.annotation.Order;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionTemplate;

import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
@Slf4j
@Order(2)
public class BadgeService implements CommandLineRunner {

    public static final int BADGE_UNLOCK_XP = 100;

    private final BadgeRepository badgeRepository;
    private final UserBadgeRepository userBadgeRepository;
    private final WorkoutRepository workoutRepository;
    private final WorkoutSetRepository workoutSetRepository;
    private final StreakRepository streakRepository;
    private final UserMuscleRankRepository rankRepository;
    private final UserRepository userRepository;
    private final FriendshipRepository friendshipRepository;
    private final BossDamageLogRepository bossDamageLogRepository;
    private final DailyWellnessLogRepository wellnessLogRepository;
    private final ProgressService progressService;
    private final PlatformTransactionManager transactionManager;

    @Override
    public void run(String... args) {
        seedBadges();
    }

    @Transactional(readOnly = true)
    public List<BadgeDTO> getAllBadges(Long userId) {
        List<Badge> allBadges = badgeRepository.findAll();
        Map<Long, LocalDateTime> unlocked = userBadgeRepository.findByUserId(userId).stream()
                .collect(Collectors.toMap(ub -> ub.getBadge().getId(), UserBadge::getUnlockedAt, (a, b) -> a));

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

    @Transactional(readOnly = true)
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

    /**
     * Evaluates and unlocks newly earned badges (used by WorkoutService where workout XP award
     * already bundles badge XP into XpAwardDTO).
     */
    @Transactional
    public List<BadgeDTO> checkAndAwardBadges(Long userId) {
        User user = userRepository.findById(userId).orElseThrow();
        List<BadgeDTO> newBadges = new ArrayList<>();

        long totalWorkouts = workoutRepository.countCompletedByUserId(userId);
        int bestStreak = streakRepository.findByUserId(userId)
                .map(s -> Math.max(
                        s.getCurrentStreak() != null ? s.getCurrentStreak() : 0,
                        s.getLongestStreak() != null ? s.getLongestStreak() : 0))
                .orElse(0);
        List<UserMuscleRank> ranks = rankRepository.findByUserId(userId);
        Set<Long> unlockedIds = userBadgeRepository.findByUserId(userId).stream()
                .map(ub -> ub.getBadge().getId())
                .collect(Collectors.toSet());

        Double cachedMaxWeight = null;
        boolean maxWeightLoaded = false;
        Long cachedFriends = null;
        Long cachedVerifiedSets = null;
        Long cachedBossHits = null;
        Long cachedWellbeingDays = null;
        Long cachedHydrationDays = null;

        List<Badge> allBadges = badgeRepository.findAll();
        for (Badge badge : allBadges) {
            if (unlockedIds.contains(badge.getId())) continue;

            String type = badge.getConditionType();
            if ("max_weight_any".equals(type) && !maxWeightLoaded) {
                cachedMaxWeight = workoutSetRepository.findMaxWeightByUser(userId);
                maxWeightLoaded = true;
            } else if ("friends_count".equals(type) && cachedFriends == null) {
                cachedFriends = (long) friendshipRepository.findFriendIds(userId).size();
            } else if ("verified_sets".equals(type) && cachedVerifiedSets == null) {
                cachedVerifiedSets = workoutSetRepository.countVerifiedSetsByUser(userId);
            } else if ("boss_hits".equals(type) && cachedBossHits == null) {
                cachedBossHits = bossDamageLogRepository.countByUserId(userId);
            } else if ("wellbeing_checkins".equals(type) && cachedWellbeingDays == null) {
                cachedWellbeingDays = wellnessLogRepository.countByUserIdAndWellbeingCheckInLoggedTrue(userId);
            } else if ("hydration_days".equals(type) && cachedHydrationDays == null) {
                cachedHydrationDays = wellnessLogRepository.countHydrationGoalDays(userId);
            }

            boolean earned = checkBadgeCondition(badge, totalWorkouts, bestStreak, ranks, cachedMaxWeight,
                    cachedFriends, cachedVerifiedSets, cachedBossHits, cachedWellbeingDays, cachedHydrationDays);
            if (earned) {
                LocalDateTime unlockedAt = insertUserBadgeIdempotently(user, badge);
                if (unlockedAt == null) {
                    unlockedIds.add(badge.getId());
                    continue;
                }
                unlockedIds.add(badge.getId());

                newBadges.add(BadgeDTO.builder()
                        .id(badge.getId())
                        .code(badge.getCode())
                        .name(badge.getName())
                        .description(badge.getDescription())
                        .iconUrl(badge.getIconUrl())
                        .category(badge.getCategory().name())
                        .unlocked(true)
                        .unlockedAt(unlockedAt)
                        .build());
            }
        }

        return newBadges;
    }

    /**
     * Unlocks newly earned badges triggered outside WorkoutService (Friends, Wellness, Boss)
     * and awards idempotent +100 XP per badge via ProgressService.awardUniqueMilestoneXp.
     */
    @Transactional
    public List<BadgeDTO> checkAndAwardBadgesWithXp(Long userId) {
        List<BadgeDTO> unlocked = checkAndAwardBadges(userId);
        for (BadgeDTO badge : unlocked) {
            String key = "[Badge:" + badge.getCode() + "]";
            progressService.awardUniqueMilestoneXp(
                    userId,
                    key,
                    BADGE_UNLOCK_XP,
                    key + " Insignia desbloqueada: " + badge.getName());
        }
        return unlocked;
    }

    private LocalDateTime insertUserBadgeIdempotently(User user, Badge badge) {
        LocalDateTime now = LocalDateTime.now();
        try {
            TransactionTemplate tx = new TransactionTemplate(transactionManager);
            tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
            return tx.execute(status -> {
                if (userBadgeRepository.existsByUserIdAndBadgeId(user.getId(), badge.getId())) {
                    return null;
                }
                UserBadge ub = UserBadge.builder()
                        .user(userRepository.getReferenceById(user.getId()))
                        .badge(badgeRepository.getReferenceById(badge.getId()))
                        .unlockedAt(now)
                        .build();
                userBadgeRepository.saveAndFlush(ub);
                return now;
            });
        } catch (DataIntegrityViolationException ex) {
            // Either another concurrent tx inserted UNIQUE(user_id, badge_id) first,
            // or user was created in the uncommitted outer transaction (invisible to REQUIRES_NEW).
            if (userBadgeRepository.existsByUserIdAndBadgeId(user.getId(), badge.getId())) {
                return null;
            }
            UserBadge ub = UserBadge.builder()
                    .user(user)
                    .badge(badge)
                    .unlockedAt(now)
                    .build();
            userBadgeRepository.saveAndFlush(ub);
            return now;
        }
    }

    private boolean checkBadgeCondition(Badge badge, long totalWorkouts, int bestStreak,
                                        List<UserMuscleRank> ranks, Double maxWeight,
                                        Long friendsCount, Long verifiedSets, Long bossHits,
                                        Long wellbeingDays, Long hydrationDays) {
        String type = badge.getConditionType();
        String value = badge.getConditionValue();

        return switch (type) {
            case "total_workouts" -> totalWorkouts >= Long.parseLong(value);
            case "streak_days" -> bestStreak >= Integer.parseInt(value);
            case "max_rank" -> {
                Rank targetRank = Rank.valueOf(value);
                yield ranks.stream().anyMatch(r -> r.getCurrentRank().ordinal() >= targetRank.ordinal());
            }
            case "max_weight_any" -> maxWeight != null && maxWeight >= Double.parseDouble(value);
            case "friends_count" -> friendsCount != null && friendsCount >= Long.parseLong(value);
            case "verified_sets" -> verifiedSets != null && verifiedSets >= Long.parseLong(value);
            case "boss_hits" -> bossHits != null && bossHits >= Long.parseLong(value);
            case "wellbeing_checkins" -> wellbeingDays != null && wellbeingDays >= Long.parseLong(value);
            case "hydration_days" -> hydrationDays != null && hydrationDays >= Long.parseLong(value);
            default -> false;
        };
    }

    private void seedBadges() {
        Set<String> existingCodes = badgeRepository.findAll().stream()
                .map(Badge::getCode)
                .collect(Collectors.toSet());

        List<Badge> candidates = new ArrayList<>();

        // STRENGTH
        candidates.add(badge("centurion", "Centurión", "Levanta 100kg en cualquier ejercicio", BadgeCategory.STRENGTH, "max_weight_any", "100"));
        candidates.add(badge("doble_centurion", "Doble Centurión", "Levanta 200kg en cualquier ejercicio", BadgeCategory.STRENGTH, "max_weight_any", "200"));
        candidates.add(badge("rank_bronze", "Bronce", "Alcanza el rango Bronce en cualquier grupo muscular", BadgeCategory.STRENGTH, "max_rank", "BRONZE_2"));
        candidates.add(badge("rank_silver", "Plata", "Alcanza el rango Plata en cualquier grupo muscular", BadgeCategory.STRENGTH, "max_rank", "SILVER_1"));
        candidates.add(badge("rank_gold", "Oro", "Alcanza el rango Oro en cualquier grupo muscular", BadgeCategory.STRENGTH, "max_rank", "GOLD_1"));
        candidates.add(badge("rank_platinum", "Platino", "Alcanza el rango Platino en cualquier grupo muscular", BadgeCategory.STRENGTH, "max_rank", "PLATINUM_1"));
        candidates.add(badge("rank_diamond", "Diamante", "Alcanza el rango Diamante en cualquier grupo muscular", BadgeCategory.STRENGTH, "max_rank", "DIAMOND"));
        candidates.add(badge("rank_elite", "Élite", "Alcanza el rango Élite en cualquier grupo muscular", BadgeCategory.STRENGTH, "max_rank", "ELITE"));

        // CONSISTENCY
        candidates.add(badge("primera_semana", "Primera Semana", "Mantén una racha de 7 días", BadgeCategory.CONSISTENCY, "streak_days", "7"));
        candidates.add(badge("mes_de_hierro", "Mes de Hierro", "Mantén una racha de 30 días", BadgeCategory.CONSISTENCY, "streak_days", "30"));
        candidates.add(badge("trimestre_imparable", "Trimestre Imparable", "Mantén una racha de 90 días", BadgeCategory.CONSISTENCY, "streak_days", "90"));
        candidates.add(badge("guerrero_del_ano", "Guerrero del Año", "Mantén una racha de 365 días", BadgeCategory.CONSISTENCY, "streak_days", "365"));
        candidates.add(badge("100_workouts", "100 Workouts", "Completa 100 entrenamientos", BadgeCategory.CONSISTENCY, "total_workouts", "100"));
        candidates.add(badge("500_workouts", "500 Workouts", "Completa 500 entrenamientos", BadgeCategory.CONSISTENCY, "total_workouts", "500"));

        // SOCIAL
        candidates.add(badge("primer_amigo", "Compañero de Hierro", "Añade tu primer amigo en CarviGym", BadgeCategory.SOCIAL, "friends_count", "1"));
        candidates.add(badge("escuadron_fitness", "Escuadrón Fitness", "Conecta con 5 amigos de entreno", BadgeCategory.SOCIAL, "friends_count", "5"));

        // SPECIAL (including Spotter AI, Boss Fight & Wellness)
        candidates.add(badge("primer_entrenamiento", "Primer Entrenamiento", "Completa tu primer workout", BadgeCategory.SPECIAL, "total_workouts", "1"));
        candidates.add(badge("diez_workouts", "Dedicado", "Completa 10 entrenamientos", BadgeCategory.SPECIAL, "total_workouts", "10"));
        candidates.add(badge("cincuenta_workouts", "Veterano", "Completa 50 entrenamientos", BadgeCategory.SPECIAL, "total_workouts", "50"));
        candidates.add(badge("spotter_verificado", "Técnica Verificada", "Registra 5 series verificadas por Spotter IA", BadgeCategory.SPECIAL, "verified_sets", "5"));
        candidates.add(badge("cazador_de_boss", "Cazador de Bosses", "Participa en 3 ataques al Boss semanal", BadgeCategory.SPECIAL, "boss_hits", "3"));
        candidates.add(badge("equilibrio_wellness", "Equilibrio Wellness", "Registra 7 check-ins de sueño y bienestar", BadgeCategory.SPECIAL, "wellbeing_checkins", "7"));
        candidates.add(badge("hidratacion_pro", "Hidratación Pro", "Cumple tu objetivo de agua 7 días", BadgeCategory.SPECIAL, "hydration_days", "7"));

        List<Badge> missing = candidates.stream()
                .filter(b -> !existingCodes.contains(b.getCode()))
                .toList();
        if (!missing.isEmpty()) {
            badgeRepository.saveAll(missing);
            log.info("Se sembraron {} badges", missing.size());
        }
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
