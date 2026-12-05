package com.carvigym.api.boss.service;

import com.carvigym.api.boss.dto.BossContributorDTO;
import com.carvigym.api.boss.dto.BossFightDTO;
import com.carvigym.api.boss.dto.BossHitDTO;
import com.carvigym.api.boss.entity.BossDamageLog;
import com.carvigym.api.boss.entity.BossFight;
import com.carvigym.api.boss.repository.BossDamageLogRepository;
import com.carvigym.api.boss.repository.BossFightRepository;
import com.carvigym.api.organization.repository.OrganizationMemberRepository;
import com.carvigym.api.progress.service.ProgressService;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.wellness.dto.DailyWellnessDTO;
import com.carvigym.api.wellness.service.WellnessService;
import com.carvigym.api.workout.entity.Workout;
import com.carvigym.api.workout.entity.WorkoutSet;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.data.domain.PageRequest;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.transaction.support.TransactionTemplate;

import java.time.DayOfWeek;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.temporal.IsoFields;
import java.time.temporal.TemporalAdjusters;
import java.util.*;
import java.util.function.Supplier;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
@Slf4j
public class BossFightService {

    private static final double VERIFIED_MULTIPLIER = 1.25;
    private static final double READINESS_BUFF_MULTIPLIER = 1.10;
    private static final int READINESS_BUFF_THRESHOLD = 80;
    private static final double CRITICAL_PR_BONUS = 1500.0;
    private static final double MIN_WORKOUT_DAMAGE = 150.0;
    static final double MAX_WORKOUT_DAMAGE = 25000.0;
    private static final double HP_PER_ATHLETE = 12000.0;
    private static final double MIN_BOSS_HP = 15000.0;
    private static final double MAX_BOSS_HP = 180000.0;
    private static final int DEFAULT_REWARD_XP = 250;

    private record BossTemplate(String name, String title, String theme) {}
    private record BossAggregate(int contributors, double totalDamage) {}

    private static final List<BossTemplate> ROSTER = List.of(
            new BossTemplate("Titán de Hierro", "El Coloso del Press", "FIRE"),
            new BossTemplate("Gólem de Gravedad", "Guardián del Rack", "ELECTRIC"),
            new BossTemplate("Hidra de Fatiga", "Devoradora de Series", "TOXIC"),
            new BossTemplate("Coloso de Obsidiana", "Señor del Peso Muerto", "SHADOW"),
            new BossTemplate("Fénix del Ácido Láctico", "Forjador de Resistencia", "PLASMA"),
            new BossTemplate("Leviatán de Acero", "Emperador de la Hipertrofia", "CYBER")
    );

    private final BossFightRepository bossFightRepository;
    private final BossDamageLogRepository damageLogRepository;
    private final UserRepository userRepository;
    private final OrganizationMemberRepository organizationMemberRepository;
    private final ProgressService progressService;
    private final WellnessService wellnessService;
    private final SimpMessagingTemplate messagingTemplate;
    private final PlatformTransactionManager transactionManager;

    static LocalDate weekStartOf(LocalDate date) {
        return date.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY));
    }

    public static double computeWorkoutDamage(Workout workout, int prCount, boolean readinessBuff) {
        double raw = 0.0;
        boolean hasWorkingSet = false;
        for (WorkoutSet s : workout.getSets()) {
            if (!s.isWorkingSet()) continue;
            hasWorkingSet = true;
            double vol = Math.max(0.0, s.getWeight() * s.getReps());
            if (Boolean.TRUE.equals(s.getVerified())) {
                vol *= VERIFIED_MULTIPLIER;
            }
            raw += vol;
        }
        if (!hasWorkingSet && !workout.getSets().isEmpty()) {
            return 0.0;
        }
        raw = Math.max(MIN_WORKOUT_DAMAGE, raw);
        if (prCount > 0) {
            raw += prCount * CRITICAL_PR_BONUS;
        }
        if (readinessBuff) {
            raw *= READINESS_BUFF_MULTIPLIER;
        }
        raw = Math.min(MAX_WORKOUT_DAMAGE, raw);
        return Math.round(raw * 10.0) / 10.0;
    }

    @Transactional
    public BossFightDTO getCurrentBoss(Long viewerId) {
        BossFight boss = getOrCreateCurrentBoss();
        Map<Long, BossAggregate> aggMap = loadBossAggregates(List.of(boss.getId()));
        Map<Long, Double> viewerMap = loadViewerDamage(List.of(boss.getId()), viewerId);
        return toDTO(boss, viewerId, true, aggMap.get(boss.getId()), viewerMap.getOrDefault(boss.getId(), 0.0));
    }

    @Transactional(readOnly = true)
    public List<BossFightDTO> getHistory(Long viewerId) {
        List<BossFight> bosses = bossFightRepository.findTop10ByOrderByWeekStartDesc();
        if (bosses.isEmpty()) {
            return List.of();
        }
        List<Long> bossIds = bosses.stream().map(BossFight::getId).toList();
        Map<Long, BossAggregate> aggMap = loadBossAggregates(bossIds);
        Map<Long, Double> viewerMap = loadViewerDamage(bossIds, viewerId);
        return bosses.stream()
                .map(b -> toDTO(b, viewerId, false, aggMap.get(b.getId()), viewerMap.getOrDefault(b.getId(), 0.0)))
                .collect(Collectors.toList());
    }

    /** Club-scoped boss snapshot for TV wallboards (returns only hits from members of that club). */
    @Transactional
    public ClubBossSnapshot getClubBossSnapshot(Collection<Long> memberUserIds) {
        BossFight boss = getOrCreateCurrentBoss();
        double maxHp = boss.getMaxHp() != null && boss.getMaxHp() > 0 ? boss.getMaxHp() : 1.0;
        double currentHp = boss.getCurrentHp() != null ? boss.getCurrentHp() : 0.0;
        double hpPercent = Math.round((currentHp / maxHp) * 1000.0) / 10.0;

        if (memberUserIds == null || memberUserIds.isEmpty()) {
            return new ClubBossSnapshot(boss.getId(), boss.getName(), boss.getTitle(), boss.getTheme(),
                    currentHp, maxHp, hpPercent, Boolean.TRUE.equals(boss.getDefeated()), 0.0, List.of());
        }
        double clubDamage = damageLogRepository.sumDamageByBossIdAndUserIds(boss.getId(), memberUserIds);
        List<BossHitDTO> clubHits = damageLogRepository
                .findRecentByBossIdAndUserIds(boss.getId(), memberUserIds, PageRequest.of(0, 8)).stream()
                .map(l -> BossHitDTO.builder()
                        .id(l.getId())
                        .bossId(boss.getId())
                        .bossName(boss.getName())
                        .bossCurrentHp(currentHp)
                        .bossMaxHp(maxHp)
                        .bossDefeated(Boolean.TRUE.equals(boss.getDefeated()))
                        .justDefeated(false)
                        .userId(l.getUser().getId())
                        .username(l.getUser().getUsername())
                        .displayName(l.getUser().getDisplayName())
                        .damage(l.getDamage())
                        .critical(Boolean.TRUE.equals(l.getIsCritical()))
                        .verifiedBonus(Boolean.TRUE.equals(l.getVerifiedBonus()))
                        .headline(l.getHeadline())
                        .createdAt(l.getCreatedAt())
                        .build())
                .toList();
        return new ClubBossSnapshot(boss.getId(), boss.getName(), boss.getTitle(), boss.getTheme(),
                currentHp, maxHp, hpPercent, Boolean.TRUE.equals(boss.getDefeated()),
                Math.round(clubDamage * 10.0) / 10.0, clubHits);
    }

    public record ClubBossSnapshot(
            Long bossId, String bossName, String bossTitle, String theme,
            double currentHp, double maxHp, double hpPercent, boolean defeated,
            double clubTotalDamage, List<BossHitDTO> recentClubHits) {}

    /**
     * Applies workout damage to the weekly boss. Avoids PostgreSQL AB-BA deadlocks and lock contention by:
     * - checking readiness buff and active clubs BEFORE acquiring the single-row boss_fights lock;
     * - never logging corpse hits when already defeated;
     * - never leaking private wellness/readiness status in public headlines or broadcasts (GDPR);
     * - awarding killing-blow & contributor XP idempotently via [Boss:B<id>] milestone keys.
     */
    @Transactional
    public BossHitDTO applyWorkoutDamage(Workout workout, int prCount) {
        User user = workout.getUser();
        if (Boolean.TRUE.equals(user.getIsDemo())) {
            BossFight current = getOrCreateCurrentBoss();
            return BossHitDTO.builder()
                    .bossId(current.getId())
                    .bossName(current.getName())
                    .bossCurrentHp(current.getCurrentHp())
                    .bossMaxHp(current.getMaxHp())
                    .bossDefeated(Boolean.TRUE.equals(current.getDefeated()))
                    .justDefeated(false)
                    .userId(user.getId())
                    .username(user.getUsername())
                    .displayName(user.getDisplayName())
                    .damage(0.0)
                    .critical(false)
                    .verifiedBonus(false)
                    .readinessBuff(false)
                    .rewardXp(0)
                    .headline("Cuenta demo aislada del Boss global")
                    .createdAt(LocalDateTime.now())
                    .build();
        }

        // Read wellness readiness and active club memberships BEFORE taking the global BossFight row lock
        boolean readinessBuff = hasReadinessBuff(user.getId());
        List<Long> activeOrgIds = organizationMemberRepository.findActiveOrganizationIdsByUserId(user.getId());

        BossFight boss = lockOrCreateCurrentBoss();

        if (Boolean.TRUE.equals(boss.getDefeated())) {
            return BossHitDTO.builder()
                    .bossId(boss.getId())
                    .bossName(boss.getName())
                    .bossCurrentHp(0.0)
                    .bossMaxHp(boss.getMaxHp())
                    .bossDefeated(true)
                    .justDefeated(false)
                    .userId(user.getId())
                    .username(user.getUsername())
                    .displayName(user.getDisplayName())
                    .damage(0.0)
                    .critical(false)
                    .verifiedBonus(false)
                    .readinessBuff(false)
                    .rewardXp(0)
                    .headline(boss.getName() + " ya cayó esta semana · ¡Nuevo Boss el lunes!")
                    .createdAt(LocalDateTime.now())
                    .build();
        }

        boolean hasVerified = workout.getSets().stream()
                .filter(WorkoutSet::isWorkingSet)
                .anyMatch(s -> Boolean.TRUE.equals(s.getVerified()));
        boolean isCritical = prCount > 0;
        double damage = computeWorkoutDamage(workout, prCount, readinessBuff);

        double newHp = Math.max(0.0, Math.round((boss.getCurrentHp() - damage) * 10.0) / 10.0);
        boss.setCurrentHp(newHp);

        boolean justDefeated = false;
        if (newHp <= 0.0) {
            boss.setDefeated(true);
            boss.setDefeatedAt(LocalDateTime.now());
            justDefeated = true;
        }
        boss = bossFightRepository.save(boss);

        String actorName = user.getDisplayName() != null && !user.getDisplayName().isBlank()
                ? user.getDisplayName()
                : user.getUsername();
        String dmgLabel = String.format(Locale.ROOT, "%.0f", damage);
        // GDPR Privacy: never expose private wellness/readiness health telemetry in public BossDamageLog headlines
        String headline;
        if (justDefeated) {
            headline = "¡Golpe de gracia! " + actorName + " derrotó a " + boss.getName() + " (-" + dmgLabel + " HP)";
        } else if (isCritical && hasVerified) {
            headline = "¡CRÍTICO + TÉCNICA! " + actorName + " infligió -" + dmgLabel + " HP (" + prCount + " PR)";
        } else if (isCritical) {
            headline = "¡GOLPE CRÍTICO! " + actorName + " infligió -" + dmgLabel + " HP (" + prCount + " PR)";
        } else if (hasVerified) {
            headline = "Técnica verificada x1.25 · " + actorName + " infligió -" + dmgLabel + " HP";
        } else {
            headline = actorName + " atacó con -" + dmgLabel + " HP";
        }

        BossDamageLog damageLog = BossDamageLog.builder()
                .boss(boss)
                .user(user)
                .workoutId(workout.getId())
                .damage(damage)
                .isCritical(isCritical)
                .verifiedBonus(hasVerified)
                .headline(headline)
                .createdAt(LocalDateTime.now())
                .build();
        damageLog = damageLogRepository.saveAndFlush(damageLog);

        int earnedRewardXp = 0;
        if (justDefeated) {
            int reward = boss.getRewardXp() != null ? boss.getRewardXp() : DEFAULT_REWARD_XP;
            Long bossId = boss.getId();
            String bossName = boss.getName();
            String bossTag = "[Boss:B" + bossId + "]";

            // Award the killing-blow athlete idempotently (their user_progress row is already held by this tx)
            earnedRewardXp = progressService.awardUniqueMilestoneXp(
                    user.getId(), bossTag, reward, bossTag + " Boss derrotado: " + bossName);

            // Collect all OTHER contributors and reward them idempotently AFTER COMMIT so boss_fights lock is released first
            List<Long> otherContributors = damageLogRepository.findDistinctContributorIds(bossId).stream()
                    .filter(id -> !id.equals(user.getId()))
                    .sorted()
                    .toList();
            if (!otherContributors.isEmpty()) {
                runAfterCommit(() -> {
                    for (Long contributorId : otherContributors) {
                        try {
                            runInNewTransaction(() -> {
                                progressService.awardUniqueMilestoneXp(
                                        contributorId, bossTag, reward, bossTag + " Boss derrotado: " + bossName);
                                return null;
                            });
                        } catch (Exception ex) {
                            log.warn("No se pudo entregar recompensa del boss {} al atleta {}: {}",
                                    bossName, contributorId, ex.getMessage());
                        }
                    }
                });
            }
            log.info("Boss semanal {} derrotado! Recompensa +{} XP para {} + {} colaboradores",
                    bossName, reward, user.getId(), otherContributors.size());
        }

        BossHitDTO privateHitDTO = BossHitDTO.builder()
                .id(damageLog.getId())
                .bossId(boss.getId())
                .bossName(boss.getName())
                .bossCurrentHp(boss.getCurrentHp())
                .bossMaxHp(boss.getMaxHp())
                .bossDefeated(Boolean.TRUE.equals(boss.getDefeated()))
                .justDefeated(justDefeated)
                .userId(user.getId())
                .username(user.getUsername())
                .displayName(user.getDisplayName())
                .damage(damage)
                .critical(isCritical)
                .verifiedBonus(hasVerified)
                .readinessBuff(readinessBuff)
                .rewardXp(earnedRewardXp)
                .headline(headline)
                .createdAt(damageLog.getCreatedAt())
                .build();

        BossHitDTO publicHitDTO = BossHitDTO.builder()
                .id(damageLog.getId())
                .bossId(boss.getId())
                .bossName(boss.getName())
                .bossCurrentHp(boss.getCurrentHp())
                .bossMaxHp(boss.getMaxHp())
                .bossDefeated(Boolean.TRUE.equals(boss.getDefeated()))
                .justDefeated(justDefeated)
                .userId(user.getId())
                .username(user.getUsername())
                .displayName(user.getDisplayName())
                .damage(damage)
                .critical(isCritical)
                .verifiedBonus(hasVerified)
                .readinessBuff(false)
                .rewardXp(earnedRewardXp)
                .headline(headline)
                .createdAt(damageLog.getCreatedAt())
                .build();

        if (!Boolean.TRUE.equals(user.getIsDemo())) {
            Long bossId = boss.getId();
            Long actorId = user.getId();
            runAfterCommit(() -> {
                messagingTemplate.convertAndSend("/topic/boss", publicHitDTO);
                for (Long orgId : activeOrgIds) {
                    Map<String, Object> clubEvent = new LinkedHashMap<>();
                    clubEvent.put("eventType", "BOSS_CLUB_HIT");
                    clubEvent.put("type", "BOSS_CLUB_HIT");
                    clubEvent.put("organizationId", orgId);
                    clubEvent.put("actorUserId", actorId);
                    clubEvent.put("targetId", bossId);
                    clubEvent.put("summary", publicHitDTO.getHeadline());
                    clubEvent.put("occurredAt", publicHitDTO.getCreatedAt());
                    clubEvent.put("hit", publicHitDTO);
                    messagingTemplate.convertAndSend("/topic/org/" + orgId + "/public", clubEvent);
                }
            });
        }
        return privateHitDTO;
    }

    /** Seeds synthetic club boss hits for demo accounts without affecting global boss HP. */
    @Transactional
    public void seedDemoClubHit(User demoUser, double damage, boolean critical, boolean verified, String headline) {
        BossFight boss = getOrCreateCurrentBoss();
        damageLogRepository.save(BossDamageLog.builder()
                .boss(boss)
                .user(demoUser)
                .damage(damage)
                .isCritical(critical)
                .verifiedBonus(verified)
                .headline(headline)
                .createdAt(LocalDateTime.now().minusMinutes(18))
                .build());
    }

    private boolean hasReadinessBuff(Long userId) {
        Optional<DailyWellnessDTO> today = wellnessService.findTodaySummary(userId);
        return today.isPresent()
                && Boolean.TRUE.equals(today.get().getWellbeingCheckInLogged())
                && today.get().getReadinessScore() != null
                && today.get().getReadinessScore() >= READINESS_BUFF_THRESHOLD;
    }

    private BossFight lockOrCreateCurrentBoss() {
        LocalDate weekStart = weekStartOf(LocalDate.now());
        return bossFightRepository.findByWeekStartForUpdate(weekStart).orElseGet(() -> {
            createWeeklyBossInNewTransaction(weekStart);
            return bossFightRepository.findByWeekStartForUpdate(weekStart).orElseThrow();
        });
    }

    private BossFight getOrCreateCurrentBoss() {
        LocalDate weekStart = weekStartOf(LocalDate.now());
        return bossFightRepository.findByWeekStart(weekStart).orElseGet(() -> {
            createWeeklyBossInNewTransaction(weekStart);
            return bossFightRepository.findByWeekStart(weekStart).orElseThrow();
        });
    }

    private void createWeeklyBossInNewTransaction(LocalDate weekStart) {
        int weekIndex = Math.floorMod(weekStart.get(IsoFields.WEEK_OF_WEEK_BASED_YEAR) + weekStart.getYear(), ROSTER.size());
        BossTemplate template = ROSTER.get(weekIndex);
        long athletes = Math.max(1L, userRepository.countByIsDemoFalse());
        double maxHp = Math.max(MIN_BOSS_HP, Math.min(MAX_BOSS_HP, athletes * HP_PER_ATHLETE));
        try {
            runInNewTransaction(() -> bossFightRepository.saveAndFlush(
                    BossFight.builder()
                            .weekStart(weekStart)
                            .name(template.name())
                            .title(template.title())
                            .theme(template.theme())
                            .maxHp(maxHp)
                            .currentHp(maxHp)
                            .defeated(false)
                            .rewardXp(DEFAULT_REWARD_XP)
                            .createdAt(LocalDateTime.now())
                            .build()));
        } catch (DataIntegrityViolationException ignored) {
            // Another concurrent transaction inserted this week's boss first.
        }
    }

    private Map<Long, BossAggregate> loadBossAggregates(Collection<Long> bossIds) {
        if (bossIds.isEmpty()) return Map.of();
        Map<Long, BossAggregate> map = new HashMap<>();
        for (Object[] row : damageLogRepository.summarizeStatsByBossIds(bossIds)) {
            long bid = ((Number) row[0]).longValue();
            int count = row[1] != null ? ((Number) row[1]).intValue() : 0;
            double total = row[2] != null ? ((Number) row[2]).doubleValue() : 0.0;
            map.put(bid, new BossAggregate(count, total));
        }
        return map;
    }

    private Map<Long, Double> loadViewerDamage(Collection<Long> bossIds, Long viewerId) {
        if (bossIds.isEmpty() || viewerId == null) return Map.of();
        Map<Long, Double> map = new HashMap<>();
        for (Object[] row : damageLogRepository.sumDamageByBossIdsAndUserId(bossIds, viewerId)) {
            long bid = ((Number) row[0]).longValue();
            double dmg = row[1] != null ? ((Number) row[1]).doubleValue() : 0.0;
            map.put(bid, dmg);
        }
        return map;
    }

    private BossFightDTO toDTO(BossFight boss, Long viewerId, boolean includeRecentHits,
                               BossAggregate aggregate, double myDamage) {
        int totalContributors = aggregate != null ? aggregate.contributors() : 0;
        double totalDealt = aggregate != null ? aggregate.totalDamage() : 0.0;
        int limit = includeRecentHits ? 15 : 3;

        List<BossContributorDTO> leaderboard = new ArrayList<>();
        if (totalContributors > 0) {
            List<Object[]> rows = damageLogRepository.findLeaderboardByBossId(boss.getId(), PageRequest.of(0, limit));
            for (Object[] row : rows) {
                Long uid = (Long) row[0];
                double dmg = row[4] != null ? ((Number) row[4]).doubleValue() : 0.0;
                int hits = row[5] != null ? ((Number) row[5]).intValue() : 0;
                int crits = row[6] != null ? ((Number) row[6]).intValue() : 0;
                double share = totalDealt > 0 ? Math.round((dmg / totalDealt) * 1000.0) / 10.0 : 0.0;
                leaderboard.add(BossContributorDTO.builder()
                        .userId(uid)
                        .username((String) row[1])
                        .displayName((String) row[2])
                        .profileImageUrl((String) row[3])
                        .totalDamage(Math.round(dmg * 10.0) / 10.0)
                        .hits(hits)
                        .criticalHits(crits)
                        .sharePercent(share)
                        .me(uid.equals(viewerId))
                        .build());
            }
        }

        List<BossHitDTO> recentHits = includeRecentHits
                ? damageLogRepository.findRecentByBossId(boss.getId(), PageRequest.of(0, 20)).stream()
                        .map(l -> BossHitDTO.builder()
                                .id(l.getId())
                                .bossId(boss.getId())
                                .bossName(boss.getName())
                                .bossCurrentHp(boss.getCurrentHp())
                                .bossMaxHp(boss.getMaxHp())
                                .bossDefeated(Boolean.TRUE.equals(boss.getDefeated()))
                                .justDefeated(false)
                                .userId(l.getUser().getId())
                                .username(l.getUser().getUsername())
                                .displayName(l.getUser().getDisplayName())
                                .damage(l.getDamage())
                                .critical(Boolean.TRUE.equals(l.getIsCritical()))
                                .verifiedBonus(Boolean.TRUE.equals(l.getVerifiedBonus()))
                                .headline(l.getHeadline())
                                .createdAt(l.getCreatedAt())
                                .build())
                        .collect(Collectors.toList())
                : List.of();

        double maxHp = boss.getMaxHp() != null && boss.getMaxHp() > 0 ? boss.getMaxHp() : 1.0;
        double currentHp = boss.getCurrentHp() != null ? boss.getCurrentHp() : 0.0;
        double hpPercent = Math.round((currentHp / maxHp) * 1000.0) / 10.0;

        return BossFightDTO.builder()
                .id(boss.getId())
                .weekStart(boss.getWeekStart())
                .weekEndsAt(boss.getWeekStart().plusWeeks(1).atStartOfDay())
                .name(boss.getName())
                .title(boss.getTitle())
                .theme(boss.getTheme())
                .maxHp(maxHp)
                .currentHp(currentHp)
                .hpPercent(hpPercent)
                .defeated(Boolean.TRUE.equals(boss.getDefeated()))
                .defeatedAt(boss.getDefeatedAt())
                .rewardXp(boss.getRewardXp() != null ? boss.getRewardXp() : DEFAULT_REWARD_XP)
                .totalContributors(totalContributors)
                .myDamage(Math.round(myDamage * 10.0) / 10.0)
                .leaderboard(leaderboard)
                .recentHits(recentHits)
                .build();
    }

    private <T> T runInNewTransaction(Supplier<T> action) {
        TransactionTemplate template = new TransactionTemplate(transactionManager);
        template.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        return template.execute(status -> action.get());
    }

    private void runAfterCommit(Runnable action) {
        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                @Override
                public void afterCommit() {
                    action.run();
                }
            });
        } else {
            action.run();
        }
    }
}
