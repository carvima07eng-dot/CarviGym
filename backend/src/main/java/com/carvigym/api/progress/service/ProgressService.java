package com.carvigym.api.progress.service;

import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.gamification.entity.Streak;
import com.carvigym.api.gamification.repository.StreakRepository;
import com.carvigym.api.progress.dto.*;
import com.carvigym.api.progress.entity.League;
import com.carvigym.api.progress.entity.LeagueState;
import com.carvigym.api.progress.entity.UserProgress;
import com.carvigym.api.progress.entity.XpEvent;
import com.carvigym.api.progress.repository.LeagueStateRepository;
import com.carvigym.api.progress.repository.UserProgressRepository;
import com.carvigym.api.progress.repository.XpEventRepository;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.workout.entity.Workout;
import com.carvigym.api.workout.entity.WorkoutSet;
import com.carvigym.api.workout.repository.WorkoutRepository;
import com.carvigym.api.workout.repository.WorkoutSetRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.event.EventListener;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionTemplate;

import java.time.DayOfWeek;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.temporal.TemporalAdjusters;
import java.util.*;
import java.util.function.Supplier;
import java.util.stream.Collectors;

/**
 * Experience points, levels and the weekly leagues. Every user sits in one league; at the end of
 * each week the top of each league moves up a tier and the bottom (or anyone who did nothing) moves down.
 */
@Service
@RequiredArgsConstructor
@Slf4j
public class ProgressService {

    static final int MAX_ZONE = 5;
    static final int XP_WORKOUT = 50;
    static final int XP_PER_SET = 5;
    static final int MAX_SETS = 30;
    static final int MAX_VOLUME_XP = 150;
    static final int XP_PER_RECORD = 40;
    static final int XP_WEEKLY_GOAL = 100;
    static final int XP_PER_BADGE = 100;
    static final int XP_PER_VERIFIED_SET = 15;
    static final int MAX_VERIFIED_SETS = 10;

    private final UserProgressRepository progressRepository;
    private final XpEventRepository xpEventRepository;
    private final LeagueStateRepository leagueStateRepository;
    private final UserRepository userRepository;
    private final WorkoutRepository workoutRepository;
    private final WorkoutSetRepository workoutSetRepository;
    private final StreakRepository streakRepository;
    private final PlatformTransactionManager transactionManager;

    // ------------------------------------------------------------------ levels

    /** Maximum n = level - 1 whose xpForLevel(n + 1) = 50*n^2 + 150*n fits in signed 64-bit long without overflow. */
    private static final long MAX_LEVEL_N = 429_496_728L;

    /** Total XP needed to reach a level: 200 for level 2, and each level costs 100 more than the one before. */
    static long xpForLevel(int level) {
        if (level <= 1) return 0L;
        long n = level - 1L;
        return 200 * n + 50 * n * (n - 1);
    }

    /** O(1) closed-form inverse of 50*n^2 + 150*n <= totalXp with negative XP & long-overflow guards. */
    public static LevelDTO levelOf(long totalXp) {
        long safeXp = Math.max(0L, totalXp);
        // 50*n^2 + 150*n - safeXp = 0 => n = floor((-3 + sqrt(9 + 4 * safeXp / 50)) / 2)
        double disc = 9.0 + (4.0 * safeXp) / 50.0;
        long n = (long) Math.floor((-3.0 + Math.sqrt(disc)) / 2.0);
        if (n < 0) n = 0;
        if (n > MAX_LEVEL_N) n = MAX_LEVEL_N;
        // Guard against floating-point boundary rounding on large XP totals (at most 1 step)
        while (n < MAX_LEVEL_N && xpForLevel((int) n + 2) <= safeXp) {
            n++;
        }
        while (n > 0 && xpForLevel((int) n + 1) > safeXp) {
            n--;
        }
        int level = (int) n + 1;
        long base = xpForLevel(level);
        long needed = 200L + 100L * n;
        return new LevelDTO(level, safeXp, safeXp - base, needed);
    }

    // ------------------------------------------------------------------ awarding

    @Transactional
    public XpAwardDTO awardWorkout(Workout workout, int newBadges) {
        return awardWorkout(workout, newBadges, countRecords(workout));
    }

    @Transactional
    public XpAwardDTO awardWorkout(Workout workout, int newBadges, int records) {
        User user = workout.getUser();
        List<WorkoutSet> workingSets = workout.getSets().stream()
                .filter(WorkoutSet::isWorkingSet)
                .toList();
        int sets = workingSets.size();

        List<XpItemDTO> items = new ArrayList<>();
        items.add(new XpItemDTO("Entreno completado", XP_WORKOUT));
        items.add(new XpItemDTO(setsLabel(sets), Math.min(sets, MAX_SETS) * XP_PER_SET));
        int volumeXp = volumeXp(workout, workingSets);
        if (volumeXp > 0) items.add(new XpItemDTO("Volumen movido", volumeXp));
        int verifiedSets = (int) workingSets.stream()
                .filter(s -> Boolean.TRUE.equals(s.getVerified()))
                .count();
        if (verifiedSets > 0) {
            int verifiedXp = Math.min(verifiedSets, MAX_VERIFIED_SETS) * XP_PER_VERIFIED_SET;
            items.add(new XpItemDTO(
                    verifiedSets == 1 ? "Técnica verificada" : verifiedSets + " series verificadas",
                    verifiedXp));
        }
        if (records > 0) {
            items.add(new XpItemDTO(records == 1 ? "Récord personal" : records + " récords personales",
                    records * XP_PER_RECORD));
        }
        boolean hitWeeklyGoal = reachedWeeklyGoal(user, workout);
        if (hitWeeklyGoal) items.add(new XpItemDTO("Objetivo semanal cumplido", XP_WEEKLY_GOAL));

        int subtotal = items.stream().mapToInt(XpItemDTO::getAmount).sum();
        double multiplier = streakRepository.findByUserId(user.getId()).map(Streak::getMultiplier).orElse(1.0);
        int streakBonus = (int) Math.round(subtotal * (multiplier - 1));
        if (streakBonus > 0) {
            items.add(new XpItemDTO(String.format(Locale.ROOT, "Bonus de racha x%.1f", multiplier), streakBonus));
        }
        if (newBadges > 0) {
            items.add(new XpItemDTO(newBadges == 1 ? "Insignia desbloqueada" : newBadges + " insignias desbloqueadas",
                    newBadges * XP_PER_BADGE));
        }
        int total = items.stream().mapToInt(XpItemDTO::getAmount).sum();

        UserProgress progress = getOrCreateForUpdate(user);
        int levelBefore = levelOf(progress.getTotalXp()).getLevel();
        progress.setTotalXp(progress.getTotalXp() + total);
        progressRepository.save(progress);
        String description = "Entreno · " + setsLabel(sets) + (hitWeeklyGoal ? " · Objetivo semanal" : "");
        xpEventRepository.save(XpEvent.builder()
                .user(user)
                .amount(total)
                .workoutId(workout.getId())
                .eventKey(workout.getId() != null ? "WORKOUT:" + workout.getId() : null)
                .description(trimTo120(description))
                .createdAt(LocalDateTime.now())
                .build());

        LevelDTO level = levelOf(progress.getTotalXp());
        return XpAwardDTO.builder()
                .total(total).multiplier(multiplier).items(items)
                .levelBefore(levelBefore).levelAfter(level.getLevel()).level(level)
                .league(progress.getLeague().name())
                .build();
    }

    @Transactional
    public void awardBonusXp(Long userId, int amount, String description) {
        if (amount <= 0) return;
        User user = userRepository.findById(userId).orElse(null);
        if (user == null) return;
        UserProgress progress = getOrCreateForUpdate(user);
        progress.setTotalXp(progress.getTotalXp() + amount);
        progressRepository.save(progress);
        String trimmed = trimTo120(description != null ? description : "Bonus XP");
        xpEventRepository.save(XpEvent.builder()
                .user(user)
                .amount(amount)
                .description(trimmed)
                .createdAt(LocalDateTime.now())
                .build());
    }

    /**
     * Atomically awards a once-per-day bonus XP milestone while holding a pessimistic lock on the
     * user's progress row so concurrent requests can never double-award daily wellness milestones.
     */
    @Transactional
    public int awardUniqueDailyBonusXp(Long userId, String uniqueTag, int amount, String description,
                                       LocalDateTime dayStart) {
        if (amount <= 0 || uniqueTag == null || uniqueTag.isBlank()) return 0;
        User user = userRepository.findById(userId).orElse(null);
        if (user == null) return 0;
        String eventKey = trimTo120(uniqueTag);
        UserProgress progress = getOrCreateForUpdate(user);
        if (xpEventRepository.existsByUserIdAndEventKeyAndCreatedAtGreaterThanEqual(userId, eventKey, dayStart)
                || xpEventRepository.existsByUserIdAndDescriptionContainingAndCreatedAtGreaterThanEqual(
                        userId, uniqueTag, dayStart)) {
            return 0;
        }
        progress.setTotalXp(progress.getTotalXp() + amount);
        progressRepository.save(progress);
        String trimmed = trimTo120(description != null ? description : uniqueTag);
        xpEventRepository.saveAndFlush(XpEvent.builder()
                .user(user)
                .amount(amount)
                .eventKey(eventKey)
                .description(trimmed)
                .createdAt(LocalDateTime.now())
                .build());
        return amount;
    }

    /**
     * Atomically awards a one-time milestone XP reward (idempotent across all time) while holding
     * a pessimistic write lock on the user's progress row.
     */
    @Transactional
    public int awardUniqueMilestoneXp(Long userId, String uniqueTag, int amount, String description) {
        if (amount <= 0 || uniqueTag == null || uniqueTag.isBlank()) return 0;
        User user = userRepository.findById(userId).orElse(null);
        if (user == null) return 0;
        String eventKey = trimTo120(uniqueTag);
        UserProgress progress = getOrCreateForUpdate(user);
        if (xpEventRepository.existsByUserIdAndEventKey(userId, eventKey)
                || xpEventRepository.existsByUserIdAndDescriptionContaining(userId, uniqueTag)) {
            return 0;
        }
        progress.setTotalXp(progress.getTotalXp() + amount);
        progressRepository.save(progress);
        String base = description != null && !description.isBlank() ? description : uniqueTag;
        if (!base.contains(uniqueTag)) {
            base = uniqueTag + " " + base;
        }
        xpEventRepository.saveAndFlush(XpEvent.builder()
                .user(user)
                .amount(amount)
                .eventKey(eventKey)
                .description(trimTo120(base))
                .createdAt(LocalDateTime.now())
                .build());
        return amount;
    }

    private static String setsLabel(int sets) {
        return sets + (sets == 1 ? " serie" : " series");
    }

    private static String trimTo120(String value) {
        return value.length() > 120 ? value.substring(0, 120) : value;
    }

    private static int volumeXp(Workout workout) {
        double volume = workout.getTotalVolume() != null ? workout.getTotalVolume() : 0;
        return (int) Math.min(volume / 100, MAX_VOLUME_XP);
    }

    private static int volumeXp(Workout workout, List<WorkoutSet> workingSets) {
        double volume = workout.getSets().isEmpty()
                ? (workout.getTotalVolume() != null ? workout.getTotalVolume() : 0.0)
                : workingSets.stream().mapToDouble(s -> {
                    double weight = s.getWeight() != null ? s.getWeight() : 0.0;
                    int reps = s.getReps() != null ? s.getReps() : 0;
                    if (reps <= 0) return 0.0;
                    return weight > 0 ? weight * reps : reps;
                }).sum();
        return (int) Math.min(Math.max(0.0, volume) / 100, MAX_VOLUME_XP);
    }

    /** Exercises whose best working-set estimated 1RM in this workout beats every earlier workout. */
    public int countRecords(Workout workout) {
        Map<Long, Double> bestHere = new HashMap<>();
        for (WorkoutSet s : workout.getSets()) {
            if (!s.isWorkingSet()) continue;
            double e1rm = s.getEstimated1RM() != null ? s.getEstimated1RM() : 0;
            if (e1rm <= 0 && s.getReps() != null && s.getReps() > 0) {
                double weight = s.getWeight() != null ? s.getWeight() : 0.0;
                e1rm = com.carvigym.api.common.util.OneRMCalculator.calculate(weight, s.getReps());
            }
            if (e1rm > 0) {
                bestHere.merge(s.getExercise().getId(), e1rm, Math::max);
            }
        }
        if (bestHere.isEmpty()) return 0;

        Map<Long, Double> previousByExercise = new HashMap<>();
        for (Object[] row : workoutSetRepository.findBest1RMByUserAndExercisesExcludingWorkout(
                workout.getUser().getId(), bestHere.keySet(), workout.getId())) {
            if (row[1] != null) {
                previousByExercise.put((Long) row[0], ((Number) row[1]).doubleValue());
            }
        }
        int records = 0;
        for (Map.Entry<Long, Double> e : bestHere.entrySet()) {
            Double before = previousByExercise.get(e.getKey());
            if (before != null && before > 0 && e.getValue() > before) records++;
        }
        return records;
    }

    /** True only once per week when the workout reaches the user's weekly goal. */
    private boolean reachedWeeklyGoal(User user, Workout workout) {
        if (user.getWeeklyGoal() == null) return false;
        LocalDate weekStart = weekStartOf(workout.getFinishedAt().toLocalDate());
        LocalDateTime weekStartAt = weekStart.atStartOfDay();
        if (xpEventRepository.existsByUserIdAndDescriptionContainingAndCreatedAtGreaterThanEqual(
                user.getId(), "Objetivo semanal", weekStartAt)) {
            return false;
        }
        long done = workoutRepository.countFinishedBetween(user.getId(),
                weekStartAt, weekStart.plusWeeks(1).atStartOfDay());
        return done >= user.getWeeklyGoal();
    }

    private UserProgress getOrCreate(User user) {
        return progressRepository.findByUserId(user.getId()).orElseGet(() -> {
            ensureProgressRowExists(user);
            return progressRepository.findByUserId(user.getId())
                    .orElseGet(() -> progressRepository.saveAndFlush(
                            UserProgress.builder().user(user).build()));
        });
    }

    private UserProgress getOrCreateForUpdate(User user) {
        return progressRepository.findByUserIdForUpdate(user.getId()).orElseGet(() -> {
            ensureProgressRowExists(user);
            return progressRepository.findByUserIdForUpdate(user.getId())
                    .orElseGet(() -> progressRepository.saveAndFlush(
                            UserProgress.builder().user(user).build()));
        });
    }

    private void ensureProgressRowExists(User user) {
        try {
            runInNewTransaction(() -> progressRepository.saveAndFlush(
                    UserProgress.builder().user(userRepository.getReferenceById(user.getId())).build()));
        } catch (DataIntegrityViolationException ignored) {
            // Either another concurrent transaction created the row first, OR user was created
            // in the current uncommitted outer transaction (invisible to REQUIRES_NEW).
        }
    }

    private <T> T runInTransaction(Supplier<T> action) {
        TransactionTemplate template = new TransactionTemplate(transactionManager);
        template.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRED);
        return template.execute(status -> action.get());
    }

    private <T> T runInNewTransaction(Supplier<T> action) {
        TransactionTemplate template = new TransactionTemplate(transactionManager);
        template.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        return template.execute(status -> action.get());
    }

    // ------------------------------------------------------------------ queries

    /**
     * Runs weekly close BEFORE opening the read/upsert transaction so HikariCP never holds two
     * simultaneous DB connections (outer TX + REQUIRES_NEW) per request.
     */
    public ProgressDTO getProgress(Long userId) {
        closeWeekIfNeeded();
        return runInTransaction(() -> {
            UserProgress progress = getOrCreate(userRepository.findById(userId)
                    .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado")));
            LocalDate weekStart = weekStartOf(LocalDate.now());
            List<Standing> table = standings(progress.getLeague(), weekStart);

            int position = 0;
            long weekXp = 0;
            for (int i = 0; i < table.size(); i++) {
                if (table.get(i).progress().getId().equals(progress.getId())) {
                    position = i + 1;
                    weekXp = table.get(i).xp();
                }
            }
            List<XpEventDTO> recent = xpEventRepository.findByUserIdOrderByCreatedAtDesc(userId, PageRequest.of(0, 10))
                    .stream().map(e -> new XpEventDTO(e.getAmount(), e.getDescription(), e.getCreatedAt()))
                    .collect(Collectors.toList());

            return ProgressDTO.builder()
                    .level(levelOf(progress.getTotalXp()))
                    .weekXp(weekXp)
                    .league(progress.getLeague().name())
                    .leaguePosition(position)
                    .leagueSize(table.size())
                    .weekEndsAt(weekStart.plusWeeks(1).atStartOfDay())
                    .lastResult(progress.getLastResult())
                    .lastResultFrom(progress.getLastResultFrom() != null ? progress.getLastResultFrom().name() : null)
                    .lastResultPosition(progress.getLastResultPosition())
                    .lastResultWeek(progress.getLastResultWeek())
                    .recentEvents(recent)
                    .build();
        });
    }

    public LeagueDTO getLeague(Long userId) {
        closeWeekIfNeeded();
        return runInTransaction(() -> {
            UserProgress mine = getOrCreate(userRepository.findById(userId)
                    .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado")));
            League league = mine.getLeague();
            LocalDate weekStart = weekStartOf(LocalDate.now());
            List<Standing> table = standings(league, weekStart);
            int n = table.size();
            int promote = promoteCount(league, n);
            int demote = demoteCount(league, n);

            List<LeagueStandingDTO> rows = new ArrayList<>();
            for (int i = 0; i < n; i++) {
                Standing s = table.get(i);
                User u = s.progress().getUser();
                String standingZone = zone(league, i, n, promote, demote, s.xp());
                if ("DEMOTE".equals(standingZone) && isProtectedByDeloadShield(u, weekStart)) {
                    standingZone = "SAFE";
                }
                rows.add(LeagueStandingDTO.builder()
                        .position(i + 1)
                        .userId(u.getId())
                        .username(u.getUsername())
                        .displayName(u.getDisplayName())
                        .profileImageUrl(u.getProfileImageUrl())
                        .weekXp(s.xp())
                        .level(levelOf(s.progress().getTotalXp()).getLevel())
                        .zone(standingZone)
                        .me(u.getId().equals(userId))
                        .build());
            }
            return LeagueDTO.builder()
                    .league(league.name())
                    .weekStart(weekStart)
                    .weekEndsAt(weekStart.plusWeeks(1).atStartOfDay())
                    .promoteCount(promote)
                    .demoteCount(demote)
                    .standings(rows)
                    .build();
        });
    }

    // ------------------------------------------------------------------ weekly leagues

    private record Standing(UserProgress progress, long xp) {}

    static LocalDate weekStartOf(LocalDate date) {
        return date.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY));
    }

    static int promoteCount(League league, int members) {
        if (league.isTop() || members == 0) return 0;
        return Math.min(MAX_ZONE, Math.max(1, (int) Math.round(members * 0.3)));
    }

    static int demoteCount(League league, int members) {
        if (league.isBottom() || members < 5) return 0;
        return Math.min(MAX_ZONE, Math.max(1, (int) Math.round(members * 0.2)));
    }

    static boolean isProtectedByDeloadShield(User user, LocalDate weekStart) {
        if (user == null || user.getDeloadShieldUntil() == null || user.getDeloadShieldLastUsed() == null) {
            return false;
        }
        LocalDate weekEnd = weekStart.plusDays(6);
        return !user.getDeloadShieldUntil().isBefore(weekStart)
                && !user.getDeloadShieldLastUsed().isAfter(weekEnd);
    }

    /** Only active users go up; anyone idle for a whole week drops, whatever the league size. */
    static String zone(League league, int index, int members, int promote, int demote, long xp) {
        if (index < promote && xp > 0) return "PROMOTE";
        if (!league.isBottom() && (index >= members - demote || xp == 0)) return "DEMOTE";
        return "SAFE";
    }

    private List<Standing> standings(League league, LocalDate weekStart) {
        List<UserProgress> members = progressRepository.findByLeagueWithUser(league);
        if (members.isEmpty()) return List.of();
        List<Long> ids = members.stream().map(p -> p.getUser().getId()).collect(Collectors.toList());
        Map<Long, Long> xpByUser = new HashMap<>();
        for (Object[] row : xpEventRepository.sumByUsersBetween(ids,
                weekStart.atStartOfDay(), weekStart.plusWeeks(1).atStartOfDay())) {
            xpByUser.put((Long) row[0], ((Number) row[1]).longValue());
        }
        return members.stream()
                .map(p -> new Standing(p, xpByUser.getOrDefault(p.getUser().getId(), 0L)))
                .sorted(Comparator.comparingLong(Standing::xp).reversed()
                        .thenComparing((Standing s) -> s.progress().getTotalXp(), Comparator.reverseOrder())
                        .thenComparing(s -> s.progress().getUser().getId()))
                .collect(Collectors.toList());
    }

    /**
     * Closes the stored week once a new one has started. Never nests REQUIRES_NEW transactions so
     * HikariCP pool starvation cannot occur under concurrency.
     */
    @Scheduled(cron = "0 0 * * * *")
    public void closeWeekIfNeeded() {
        LocalDate current = weekStartOf(LocalDate.now());
        LeagueState snapshot = leagueStateRepository.findById(LeagueState.SINGLETON_ID).orElse(null);
        if (snapshot != null && !snapshot.getWeekStart().isBefore(current)) {
            return;
        }
        if (snapshot == null) {
            try {
                runInNewTransaction(() -> leagueStateRepository.saveAndFlush(
                        new LeagueState(LeagueState.SINGLETON_ID, current)));
                return;
            } catch (DataIntegrityViolationException ignored) {
                // Another instance initialized LeagueState concurrently; fall through to lock & re-check
            }
        }
        runInNewTransaction(() -> {
            LeagueState state = leagueStateRepository.findByIdForUpdate(LeagueState.SINGLETON_ID).orElse(null);
            if (state == null || !state.getWeekStart().isBefore(current)) {
                return null;
            }
            closeWeekInternal(state.getWeekStart());
            state.setWeekStart(current);
            leagueStateRepository.save(state);
            return null;
        });
    }

    @Transactional
    public void closeWeek(LocalDate weekStart) {
        closeWeekInternal(weekStart);
    }

    private void closeWeekInternal(LocalDate weekStart) {
        // Score every league before moving anyone, so a promoted user is not scored twice
        Map<League, List<Standing>> tables = new EnumMap<>(League.class);
        for (League league : League.values()) tables.put(league, standings(league, weekStart));

        int moved = 0;
        for (Map.Entry<League, List<Standing>> entry : tables.entrySet()) {
            League league = entry.getKey();
            List<Standing> table = entry.getValue();
            int n = table.size();
            int promote = promoteCount(league, n);
            int demote = demoteCount(league, n);
            for (int i = 0; i < n; i++) {
                Standing s = table.get(i);
                UserProgress p = s.progress();
                String finalZone = zone(league, i, n, promote, demote, s.xp());
                if ("DEMOTE".equals(finalZone) && isProtectedByDeloadShield(p.getUser(), weekStart)) {
                    finalZone = "SAFE";
                }
                League newLeague = league;
                String result;
                switch (finalZone) {
                    case "PROMOTE" -> { newLeague = league.up(); result = "PROMOTED"; moved++; }
                    case "DEMOTE" -> { newLeague = league.down(); result = "DEMOTED"; moved++; }
                    default -> result = "STAYED";
                }
                // Targeted UPDATE only touching league/lastResult columns — NEVER overwrites concurrent totalXp!
                progressRepository.updateWeeklyLeagueResult(
                        p.getId(), newLeague, result, league, i + 1, weekStart);
            }
        }
        log.info("Semana de ligas {} cerrada: {} usuarios cambian de liga", weekStart, moved);
    }

    // ------------------------------------------------------------------ startup

    /**
     * Gives users who existed before XP the experience their past workouts would have earned,
     * dated on each workout so it does not inflate the current week.
     */
    @EventListener(ApplicationReadyEvent.class)
    public void onStartup() {
        runInTransaction(() -> {
            List<Long> missing = progressRepository.findUserIdsWithoutProgress();
            for (Long userId : missing) {
                User user = userRepository.findById(userId).orElseThrow();
                long total = 0;
                List<XpEvent> events = new ArrayList<>();
                for (Workout w : workoutRepository.findCompletedByUserId(userId, Pageable.unpaged())) {
                    int sets = (int) w.getSets().stream().filter(WorkoutSet::isWorkingSet).count();
                    int xp = XP_WORKOUT + Math.min(sets, MAX_SETS) * XP_PER_SET + volumeXp(w);
                    total += xp;
                    events.add(XpEvent.builder().user(user).amount(xp).workoutId(w.getId())
                            .eventKey(w.getId() != null ? "WORKOUT:" + w.getId() : null)
                            .description("Entreno · " + setsLabel(sets))
                            .createdAt(w.getFinishedAt()).build());
                }
                xpEventRepository.saveAll(events);
                progressRepository.save(UserProgress.builder().user(user).totalXp(total).build());
            }
            if (!missing.isEmpty()) log.info("Progreso inicial calculado para {} usuarios", missing.size());
            return null;
        });
        closeWeekIfNeeded();
    }
}
