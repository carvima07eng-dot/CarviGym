package com.carvigym.api.gamification.service;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.exercise.repository.ExerciseRepository;
import com.carvigym.api.friends.repository.FriendshipRepository;
import com.carvigym.api.gamification.dto.ChallengeCreateRequest;
import com.carvigym.api.gamification.dto.ChallengeDTO;
import com.carvigym.api.gamification.dto.ChallengeLeaderboardDTO;
import com.carvigym.api.gamification.entity.*;
import com.carvigym.api.gamification.repository.ChallengeParticipantRepository;
import com.carvigym.api.gamification.repository.ChallengeRepository;
import com.carvigym.api.organization.entity.Organization;
import com.carvigym.api.organization.entity.OrganizationMember;
import com.carvigym.api.organization.repository.GymCheckInRepository;
import com.carvigym.api.organization.repository.OrganizationMemberRepository;
import com.carvigym.api.progress.service.ProgressService;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.wellness.repository.DailyWellnessLogRepository;
import com.carvigym.api.workout.entity.Workout;
import com.carvigym.api.workout.entity.WorkoutSet;
import com.carvigym.api.workout.repository.WorkoutRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.event.EventListener;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.*;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
@Slf4j
public class ChallengeService {

    public static final String METRIC_MAX_WEIGHT = "max_weight";
    public static final String METRIC_TOTAL_VOLUME = "total_volume";
    public static final String METRIC_TOTAL_WORKOUTS = "total_workouts";
    public static final String METRIC_TOTAL_STEPS = "total_steps";
    public static final String METRIC_WELLNESS_CHECKINS = "wellness_checkins";
    public static final String METRIC_CLUB_CHECKINS = "club_checkins";

    public static final int MAX_CUSTOM_REWARD_XP = 300;

    private static final Set<String> METRICS =
            Set.of(METRIC_MAX_WEIGHT, METRIC_TOTAL_VOLUME, METRIC_TOTAL_WORKOUTS);
    public static final Set<String> ORG_METRICS =
            Set.of(METRIC_TOTAL_STEPS, METRIC_WELLNESS_CHECKINS, METRIC_CLUB_CHECKINS,
                    METRIC_TOTAL_WORKOUTS, METRIC_TOTAL_VOLUME);

    private static final Map<MuscleGroup, String> MUSCLE_NAMES_ES = Map.ofEntries(
            Map.entry(MuscleGroup.CHEST, "pecho"),
            Map.entry(MuscleGroup.BACK, "espalda"),
            Map.entry(MuscleGroup.SHOULDERS, "hombros"),
            Map.entry(MuscleGroup.BICEPS, "bíceps"),
            Map.entry(MuscleGroup.TRICEPS, "tríceps"),
            Map.entry(MuscleGroup.FOREARMS, "antebrazos"),
            Map.entry(MuscleGroup.QUADRICEPS, "cuádriceps"),
            Map.entry(MuscleGroup.HAMSTRINGS, "isquiotibiales"),
            Map.entry(MuscleGroup.GLUTES, "glúteos"),
            Map.entry(MuscleGroup.CALVES, "gemelos"),
            Map.entry(MuscleGroup.ABS, "abdominales"),
            Map.entry(MuscleGroup.CORE, "core"),
            Map.entry(MuscleGroup.TRAPS, "trapecios"),
            Map.entry(MuscleGroup.LATS, "dorsales")
    );

    private record RewardPayout(Long userId, Long challengeId, int rewardXp, String title) {}

    private final ChallengeRepository challengeRepository;
    private final ChallengeParticipantRepository participantRepository;
    private final ExerciseRepository exerciseRepository;
    private final FriendshipRepository friendshipRepository;
    private final OrganizationMemberRepository organizationMemberRepository;
    private final DailyWellnessLogRepository wellnessLogRepository;
    private final GymCheckInRepository checkInRepository;
    private final WorkoutRepository workoutRepository;
    private final ProgressService progressService;

    @EventListener(ApplicationReadyEvent.class)
    @Transactional
    public void ensureActiveChallenges() {
        deactivateExpiredChallenges();
        List<Challenge> active = challengeRepository.findActiveChallenges();
        LocalDate today = LocalDate.now();
        boolean hasGlobalWeekly = active.stream().anyMatch(c ->
                c.getScope() == ChallengeScope.GLOBAL
                        && c.getType() == ChallengeType.WEEKLY
                        && !today.isAfter(c.getEndDate()));
        boolean hasGlobalMonthly = active.stream().anyMatch(c ->
                c.getScope() == ChallengeScope.GLOBAL
                        && c.getType() == ChallengeType.MONTHLY
                        && !today.isAfter(c.getEndDate()));
        if (!hasGlobalWeekly) {
            generateWeeklyChallenges();
        }
        if (!hasGlobalMonthly) {
            generateMonthlyChallenges();
        }
    }

    /**
     * 2-phase deadlock-safe workout challenge update:
     * Phase 1 locks ChallengeParticipant rows in deterministic (challenge_id ASC, id ASC) order and updates progress;
     * Phase 2 sorts payouts by userId ASC and awards idempotent milestone XP via [Reto:C<id>].
     */
    @Transactional
    public void updateProgressForWorkout(Long userId, Workout workout) {
        LocalDate today = LocalDate.now();
        List<ChallengeParticipant> participants =
                participantRepository.findByUserIdAndChallengeIsActiveTrueOrderByChallengeIdAscIdAscForUpdate(userId);
        if (participants.isEmpty()) return;

        List<RewardPayout> pendingPayouts = new ArrayList<>();
        for (ChallengeParticipant participant : participants) {
            Challenge challenge = participant.getChallenge();
            if (!Boolean.TRUE.equals(challenge.getIsActive())
                    || today.isBefore(challenge.getStartDate()) || today.isAfter(challenge.getEndDate())) {
                continue;
            }
            if (challenge.getScope() == ChallengeScope.ORGANIZATION) {
                if (METRIC_TOTAL_WORKOUTS.equals(challenge.getTargetMetric())
                        || METRIC_TOTAL_VOLUME.equals(challenge.getTargetMetric())) {
                    Map<Long, Double> scores = computeMetricScoresForUsers(challenge, List.of(userId));
                    double val = scores.getOrDefault(userId, 0.0);
                    participant.setCurrentValue(Math.round(val * 10.0) / 10.0);
                    collectRewardIfTargetMet(challenge, participant, pendingPayouts);
                }
                continue;
            }
            List<WorkoutSet> sets = workout.getSets().stream()
                    .filter(s -> setCountsFor(challenge, s))
                    .toList();
            double current = participant.getCurrentValue() != null ? participant.getCurrentValue() : 0.0;
            boolean hasFilter = challenge.getTargetExercise() != null || challenge.getTargetMuscleGroup() != null;

            switch (challenge.getTargetMetric()) {
                case METRIC_MAX_WEIGHT -> sets.stream().mapToDouble(WorkoutSet::getWeight).max()
                        .ifPresent(max -> participant.setCurrentValue(Math.max(current, max)));
                case METRIC_TOTAL_VOLUME -> participant.setCurrentValue(current
                        + sets.stream().mapToDouble(s -> s.getWeight() * s.getReps()).sum());
                case METRIC_TOTAL_WORKOUTS -> {
                    if (!hasFilter || !sets.isEmpty()) {
                        participant.setCurrentValue(current + 1);
                    }
                }
                default -> { /* org wellness/check-in metrics handled on their write paths */ }
            }
            collectRewardIfTargetMet(challenge, participant, pendingPayouts);
        }
        participantRepository.saveAllAndFlush(participants);
        dispatchPayoutsDeterministically(pendingPayouts);
    }

    /**
     * Write-path update for active org wellness challenges (total_steps, wellness_checkins)
     * so HTTP GET endpoints remain strictly read-only with zero locks.
     */
    @Transactional
    public void updateProgressForWellness(Long userId) {
        LocalDate today = LocalDate.now();
        // Scalar check loads ZERO ChallengeParticipant entities into Hibernate L1 cache before FOR UPDATE!
        if (!participantRepository.existsActiveOrgChallengeForUserAndMetrics(
                userId, List.of(METRIC_TOTAL_STEPS, METRIC_WELLNESS_CHECKINS), today)) {
            return;
        }

        List<ChallengeParticipant> locked =
                participantRepository.findByUserIdAndChallengeIsActiveTrueOrderByChallengeIdAscIdAscForUpdate(userId);
        List<RewardPayout> pendingPayouts = new ArrayList<>();
        for (ChallengeParticipant cp : locked) {
            Challenge c = cp.getChallenge();
            if (c.getScope() != ChallengeScope.ORGANIZATION
                    || !Boolean.TRUE.equals(c.getIsActive())
                    || today.isBefore(c.getStartDate()) || today.isAfter(c.getEndDate())) {
                continue;
            }
            if (!METRIC_TOTAL_STEPS.equals(c.getTargetMetric())
                    && !METRIC_WELLNESS_CHECKINS.equals(c.getTargetMetric())) {
                continue;
            }
            Map<Long, Double> scores = computeMetricScoresForUsers(c, List.of(userId));
            double val = scores.getOrDefault(userId, 0.0);
            cp.setCurrentValue(Math.round(val * 10.0) / 10.0);
            collectRewardIfTargetMet(c, cp, pendingPayouts);
        }
        participantRepository.saveAllAndFlush(locked);
        dispatchPayoutsDeterministically(pendingPayouts);
    }

    /**
     * Write-path update for active org check-in challenges (club_checkins)
     * so HTTP GET endpoints remain strictly read-only with zero locks.
     */
    @Transactional
    public void updateProgressForCheckIn(Long orgId, Long userId) {
        LocalDate today = LocalDate.now();
        // Scalar check loads ZERO ChallengeParticipant entities into Hibernate L1 cache before FOR UPDATE!
        if (!participantRepository.existsActiveOrgChallengeForOrgUserAndMetric(
                orgId, userId, METRIC_CLUB_CHECKINS, today)) {
            return;
        }

        List<ChallengeParticipant> locked =
                participantRepository.findByUserIdAndChallengeIsActiveTrueOrderByChallengeIdAscIdAscForUpdate(userId);
        List<RewardPayout> pendingPayouts = new ArrayList<>();
        for (ChallengeParticipant cp : locked) {
            Challenge c = cp.getChallenge();
            if (c.getScope() != ChallengeScope.ORGANIZATION
                    || c.getOrganization() == null || !orgId.equals(c.getOrganization().getId())
                    || !Boolean.TRUE.equals(c.getIsActive())
                    || today.isBefore(c.getStartDate()) || today.isAfter(c.getEndDate())
                    || !METRIC_CLUB_CHECKINS.equals(c.getTargetMetric())) {
                continue;
            }
            Map<Long, Double> scores = computeMetricScoresForUsers(c, List.of(userId));
            double val = scores.getOrDefault(userId, 0.0);
            cp.setCurrentValue(Math.round(val * 10.0) / 10.0);
            collectRewardIfTargetMet(c, cp, pendingPayouts);
        }
        participantRepository.saveAllAndFlush(locked);
        dispatchPayoutsDeterministically(pendingPayouts);
    }

    /**
     * 2-phase deterministic recomputation of all participant scores for an ACTIVE organization challenge.
     * Phase 1 locks participants in id ASC order & persists progress; Phase 2 pays XP sorted by userId ASC.
     */
    @Transactional
    public void recomputeOrganizationChallenge(Challenge challenge) {
        LocalDate today = LocalDate.now();
        if (challenge == null || !Boolean.TRUE.equals(challenge.getIsActive())
                || today.isAfter(challenge.getEndDate())
                || challenge.getScope() != ChallengeScope.ORGANIZATION || challenge.getOrganization() == null) {
            return;
        }
        List<ChallengeParticipant> participants = participantRepository.findByChallengeIdOrderByIdAscForUpdate(challenge.getId());
        if (participants.isEmpty()) return;

        List<Long> userIds = participants.stream().map(p -> p.getUser().getId()).toList();
        Map<Long, Double> scores = computeMetricScoresForUsers(challenge, userIds);

        List<RewardPayout> pendingPayouts = new ArrayList<>();
        for (ChallengeParticipant cp : participants) {
            double val = scores.getOrDefault(cp.getUser().getId(), 0.0);
            cp.setCurrentValue(Math.round(val * 10.0) / 10.0);
            collectRewardIfTargetMet(challenge, cp, pendingPayouts);
        }
        participantRepository.saveAllAndFlush(participants);
        dispatchPayoutsDeterministically(pendingPayouts);
    }

    private void recomputeSingleParticipant(Challenge challenge, ChallengeParticipant cp) {
        LocalDate today = LocalDate.now();
        if (!Boolean.TRUE.equals(challenge.getIsActive()) || today.isAfter(challenge.getEndDate())) return;
        ChallengeParticipant locked = cp.getId() != null
                ? participantRepository.findByIdForUpdate(cp.getId()).orElse(cp)
                : cp;
        Map<Long, Double> scores = computeMetricScoresForUsers(challenge, List.of(locked.getUser().getId()));
        double val = scores.getOrDefault(locked.getUser().getId(), 0.0);
        locked.setCurrentValue(Math.round(val * 10.0) / 10.0);
        List<RewardPayout> pendingPayouts = new ArrayList<>();
        collectRewardIfTargetMet(challenge, locked, pendingPayouts);
        participantRepository.saveAndFlush(locked);
        dispatchPayoutsDeterministically(pendingPayouts);
    }

    private Map<Long, Double> computeMetricScoresForUsers(Challenge challenge, Collection<Long> userIds) {
        if (userIds.isEmpty()) return Map.of();
        Map<Long, Double> map = new HashMap<>();
        LocalDate start = challenge.getStartDate();
        LocalDate end = challenge.getEndDate();
        LocalDateTime startDt = start.atStartOfDay();
        LocalDateTime endDt = end.plusDays(1).atStartOfDay();

        switch (challenge.getTargetMetric()) {
            case METRIC_TOTAL_STEPS -> {
                for (Object[] row : wellnessLogRepository.sumStepsByUsersBetween(userIds, start, end)) {
                    map.put(((Number) row[0]).longValue(), row[1] != null ? ((Number) row[1]).doubleValue() : 0.0);
                }
            }
            case METRIC_WELLNESS_CHECKINS -> {
                for (Object[] row : wellnessLogRepository.countWellbeingCheckInsByUsersBetween(userIds, start, end)) {
                    map.put(((Number) row[0]).longValue(), row[1] != null ? ((Number) row[1]).doubleValue() : 0.0);
                }
            }
            case METRIC_CLUB_CHECKINS -> {
                Long orgId = challenge.getOrganization().getId();
                for (Object[] row : checkInRepository.countByUsersBetween(orgId, userIds, startDt, endDt)) {
                    map.put(((Number) row[0]).longValue(), row[1] != null ? ((Number) row[1]).doubleValue() : 0.0);
                }
            }
            case METRIC_TOTAL_WORKOUTS -> {
                for (Object[] row : workoutRepository.summarizeFinishedByUsersBetween(userIds, startDt, endDt)) {
                    map.put(((Number) row[0]).longValue(), row[1] != null ? ((Number) row[1]).doubleValue() : 0.0);
                }
            }
            case METRIC_TOTAL_VOLUME -> {
                for (Object[] row : workoutRepository.summarizeFinishedByUsersBetween(userIds, startDt, endDt)) {
                    map.put(((Number) row[0]).longValue(), row[2] != null ? ((Number) row[2]).doubleValue() : 0.0);
                }
            }
            default -> { /* unsupported metric */ }
        }
        return map;
    }

    private void collectRewardIfTargetMet(Challenge challenge, ChallengeParticipant participant, List<RewardPayout> payouts) {
        if (challenge.getTargetValue() == null || challenge.getTargetValue() <= 0) return;
        if (Boolean.TRUE.equals(participant.getRewardClaimed())) return;
        double current = participant.getCurrentValue() != null ? participant.getCurrentValue() : 0.0;
        if (current >= challenge.getTargetValue()) {
            participant.setRewardClaimed(true);
            int reward = effectiveRewardXp(challenge);
            if (reward > 0) {
                payouts.add(new RewardPayout(participant.getUser().getId(), challenge.getId(), reward, challenge.getTitle()));
            }
        }
    }

    private void dispatchPayoutsDeterministically(List<RewardPayout> payouts) {
        if (payouts.isEmpty()) return;
        payouts.sort(Comparator.comparing(RewardPayout::userId).thenComparing(RewardPayout::challengeId));
        for (RewardPayout p : payouts) {
            String tag = "[Reto:C" + p.challengeId() + "]";
            progressService.awardUniqueMilestoneXp(
                    p.userId(),
                    tag,
                    p.rewardXp(),
                    tag + " Reto completado: " + p.title());
        }
    }

    private static int effectiveRewardXp(Challenge challenge) {
        if (challenge.getOrganization() != null && Boolean.TRUE.equals(challenge.getOrganization().getIsDemo())) {
            return 0;
        }
        if (challenge.getRewardXp() != null) {
            return Math.max(0, challenge.getRewardXp());
        }
        return 0;
    }

    private boolean setCountsFor(Challenge challenge, WorkoutSet set) {
        if (set == null || !set.isWorkingSet()) {
            return false;
        }
        if (challenge.getTargetExercise() != null
                && !challenge.getTargetExercise().getId().equals(set.getExercise().getId())) {
            return false;
        }
        return challenge.getTargetMuscleGroup() == null
                || challenge.getTargetMuscleGroup() == set.getExercise().getMuscleGroup();
    }

    @Transactional(readOnly = true)
    public List<ChallengeDTO> getActiveChallenges(Long userId) {
        List<Challenge> allActive = challengeRepository.findActiveChallenges();
        if (allActive.isEmpty()) return List.of();

        Set<Long> friendIds = new HashSet<>(friendshipRepository.findFriendIds(userId));
        Set<Long> myOrgIds = new HashSet<>(organizationMemberRepository.findActiveOrganizationIdsByUserId(userId));
        LocalDate today = LocalDate.now();
        List<Challenge> visible = allActive.stream()
                .filter(c -> !today.isAfter(c.getEndDate()))
                .filter(c -> isVisibleTo(c, userId, friendIds, myOrgIds))
                .toList();
        if (visible.isEmpty()) return List.of();

        return mapChallengeDTOs(visible, userId);
    }

    @Transactional(readOnly = true)
    public List<ChallengeDTO> getOrganizationChallenges(Long orgId, Long userId) {
        List<Challenge> orgChallenges = challengeRepository.findByOrganizationIdOrderByIsActiveDescEndDateAsc(orgId);
        if (orgChallenges.isEmpty()) return List.of();
        return mapChallengeDTOs(orgChallenges, userId);
    }

    @Transactional
    public ChallengeDTO createOrganizationChallenge(Organization org, User creator,
                                                    String title, String description,
                                                    String targetMetric, String teamMode,
                                                    LocalDate startDate, LocalDate endDate,
                                                    Double targetValue, Integer rewardXp,
                                                    boolean autoEnrollActiveMembers) {
        if (!ORG_METRICS.contains(targetMetric)) {
            throw new BadRequestException("Métrica de reto de club no válida. Usa: " + String.join(", ", ORG_METRICS));
        }
        boolean isDemo = Boolean.TRUE.equals(org.getIsDemo());
        LocalDate today = LocalDate.now();
        LocalDate effectiveStart = startDate != null ? startDate : today;
        if (!isDemo && effectiveStart.isBefore(today)) {
            throw new BadRequestException("La fecha de inicio del reto no puede ser anterior a hoy.");
        }
        LocalDate effectiveEnd = endDate != null ? endDate : effectiveStart.plusWeeks(2);
        if (effectiveEnd.isBefore(effectiveStart)) {
            throw new BadRequestException("La fecha de fin no puede ser anterior a la fecha de inicio.");
        }
        String normalizedTeamMode = "DEPARTMENT".equalsIgnoreCase(teamMode) ? "DEPARTMENT" : "INDIVIDUAL";
        int effectiveReward = isDemo
                ? 0
                : (rewardXp != null ? Math.max(0, Math.min(MAX_CUSTOM_REWARD_XP, rewardXp)) : 150);

        Challenge challenge = Challenge.builder()
                .title(title.trim())
                .description(description.trim())
                .type(ChallengeType.CUSTOM)
                .scope(ChallengeScope.ORGANIZATION)
                .organization(org)
                .createdBy(creator)
                .targetMetric(targetMetric)
                .teamMode(normalizedTeamMode)
                .targetValue(targetValue)
                .rewardXp(effectiveReward)
                .startDate(effectiveStart)
                .endDate(effectiveEnd)
                .isActive(true)
                .build();
        challenge = challengeRepository.save(challenge);

        LocalDateTime now = LocalDateTime.now();
        if (autoEnrollActiveMembers) {
            List<OrganizationMember> members = organizationMemberRepository.findByOrganizationIdOrderByJoinedAtAsc(org.getId());
            List<ChallengeParticipant> batch = new ArrayList<>();
            for (OrganizationMember m : members) {
                if (m.getMembershipStatus().canCheckIn()) {
                    batch.add(ChallengeParticipant.builder()
                            .challenge(challenge)
                            .user(m.getUser())
                            .currentValue(0.0)
                            .rewardClaimed(false)
                            .joinedAt(now)
                            .build());
                }
            }
            if (!batch.isEmpty()) {
                participantRepository.saveAll(batch);
            }
        } else {
            participantRepository.save(ChallengeParticipant.builder()
                    .challenge(challenge)
                    .user(creator)
                    .currentValue(0.0)
                    .rewardClaimed(false)
                    .joinedAt(now)
                    .build());
        }

        recomputeOrganizationChallenge(challenge);
        return toChallengeDTO(challenge, creator.getId());
    }

    @Transactional(readOnly = true)
    public ChallengeDTO getChallengeDetail(Long challengeId, Long userId) {
        Challenge challenge = challengeRepository.findById(challengeId)
                .orElseThrow(() -> new ResourceNotFoundException("Desafío no encontrado"));
        assertCanAccess(challenge, userId);
        return toChallengeDTO(challenge, userId);
    }

    @Transactional(readOnly = true)
    public List<ChallengeLeaderboardDTO> getChallengeLeaderboard(Long challengeId, Long userId) {
        Challenge challenge = challengeRepository.findById(challengeId)
                .orElseThrow(() -> new ResourceNotFoundException("Desafío no encontrado"));
        assertCanAccess(challenge, userId);

        List<ChallengeParticipant> participants = participantRepository
                .findByChallengeIdOrderByCurrentValueDesc(challengeId);

        List<ChallengeLeaderboardDTO> result = new ArrayList<>();
        int pos = 1;
        for (ChallengeParticipant cp : participants) {
            User user = cp.getUser();
            result.add(ChallengeLeaderboardDTO.builder()
                    .position(pos++)
                    .userId(user.getId())
                    .username(user.getUsername())
                    .displayName(user.getDisplayName())
                    .profileImageUrl(user.getProfileImageUrl())
                    .currentValue(cp.getCurrentValue())
                    .build());
        }
        return result;
    }

    @Transactional
    public void joinChallenge(Long challengeId, User user) {
        Challenge challenge = challengeRepository.findById(challengeId)
                .orElseThrow(() -> new ResourceNotFoundException("Desafío no encontrado"));
        assertCanAccess(challenge, user.getId());

        if (!Boolean.TRUE.equals(challenge.getIsActive()) || LocalDate.now().isAfter(challenge.getEndDate())) {
            throw new BadRequestException("El desafío ya no está activo");
        }

        if (participantRepository.existsByChallengeIdAndUserId(challengeId, user.getId())) {
            throw new BadRequestException("Ya estás participando en este desafío");
        }

        ChallengeParticipant participant = ChallengeParticipant.builder()
                .challenge(challenge)
                .user(user)
                .currentValue(0.0)
                .rewardClaimed(false)
                .joinedAt(LocalDateTime.now())
                .build();

        participant = participantRepository.saveAndFlush(participant);
        if (challenge.getScope() == ChallengeScope.ORGANIZATION) {
            recomputeSingleParticipant(challenge, participant);
        }
    }

    @Transactional
    public ChallengeDTO createChallenge(ChallengeCreateRequest request, User user) {
        if (!METRICS.contains(request.getTargetMetric())) {
            throw new BadRequestException("Métrica no válida. Usa: " + String.join(", ", METRICS));
        }
        if (METRIC_MAX_WEIGHT.equals(request.getTargetMetric()) && request.getTargetExerciseId() == null) {
            throw new BadRequestException("La métrica max_weight requiere un ejercicio objetivo");
        }
        LocalDate startDate = LocalDate.now();
        LocalDate endDate = request.getType() == ChallengeType.WEEKLY
                ? startDate.plusWeeks(1)
                : startDate.plusMonths(1);

        Exercise targetExercise = null;
        if (request.getTargetExerciseId() != null) {
            targetExercise = exerciseRepository.findById(request.getTargetExerciseId())
                    .orElseThrow(() -> new ResourceNotFoundException("Ejercicio no encontrado"));
            if (!Boolean.TRUE.equals(targetExercise.getIsDefault())
                    && (targetExercise.getCreatedBy() == null
                    || !targetExercise.getCreatedBy().getId().equals(user.getId()))) {
                throw new ForbiddenException("No tienes acceso a este ejercicio");
            }
            if (request.getTargetMuscleGroup() != null
                    && targetExercise.getMuscleGroup() != request.getTargetMuscleGroup()) {
                throw new BadRequestException("El ejercicio seleccionado no corresponde al grupo muscular indicado");
            }
        }

        Challenge challenge = Challenge.builder()
                .title(request.getTitle().trim())
                .description(request.getDescription().trim())
                .type(request.getType())
                .scope(ChallengeScope.FRIENDS)
                .createdBy(user)
                .targetExercise(targetExercise)
                .targetMuscleGroup(request.getTargetMuscleGroup())
                .targetMetric(request.getTargetMetric())
                .rewardXp(0)
                .startDate(startDate)
                .endDate(endDate)
                .isActive(true)
                .build();

        challenge = challengeRepository.save(challenge);

        ChallengeParticipant creator = ChallengeParticipant.builder()
                .challenge(challenge)
                .user(user)
                .currentValue(0.0)
                .rewardClaimed(false)
                .joinedAt(LocalDateTime.now())
                .build();
        participantRepository.save(creator);

        return buildDTO(challenge, 1, true, 0.0, false);
    }

    @Scheduled(cron = "0 0 1 * * MON")
    @Transactional
    public void generateWeeklyChallenges() {
        log.info("Generando desafíos semanales...");
        List<Exercise> exercises = exerciseRepository.findByIsDefaultTrue();
        Random random = new Random();

        if (!exercises.isEmpty()) {
            Exercise randomExercise = exercises.get(random.nextInt(exercises.size()));
            createSystemChallenge(
                    "Supera tu PR en " + randomExercise.getName(),
                    "Registra tu mejor peso en " + randomExercise.getName() + " esta semana",
                    ChallengeType.WEEKLY,
                    randomExercise, null, METRIC_MAX_WEIGHT,
                    60.0, 120
            );
        }

        List<MuscleGroup> availableGroups = exercises.stream()
                .map(Exercise::getMuscleGroup)
                .distinct()
                .toList();
        MuscleGroup randomGroup = availableGroups.isEmpty()
                ? MuscleGroup.CHEST
                : availableGroups.get(random.nextInt(availableGroups.size()));
        String muscleLabel = MUSCLE_NAMES_ES.getOrDefault(randomGroup, randomGroup.name());
        createSystemChallenge(
                "Volumen total en " + muscleLabel,
                "Acumula 5.000 kg de volumen en " + muscleLabel + " esta semana",
                ChallengeType.WEEKLY,
                null, randomGroup, METRIC_TOTAL_VOLUME,
                5000.0, 150
        );

        log.info("Desafíos semanales generados.");
    }

    @Scheduled(cron = "0 0 1 1 * *")
    @Transactional
    public void generateMonthlyChallenges() {
        log.info("Generando desafíos mensuales...");

        createSystemChallenge(
                "Entrena 20 días este mes",
                "Completa 20 entrenamientos en un mes",
                ChallengeType.MONTHLY,
                null, null, METRIC_TOTAL_WORKOUTS,
                20.0, 300
        );

        log.info("Desafíos mensuales generados.");
    }

    @Scheduled(cron = "0 0 2 * * *")
    @Transactional
    public void deactivateExpiredChallenges() {
        List<Challenge> active = challengeRepository.findByIsActiveTrue();
        LocalDate today = LocalDate.now();
        for (Challenge c : active) {
            if (c.getEndDate().isBefore(today)) {
                c.setIsActive(false);
                challengeRepository.save(c);
            }
        }
    }

    private void createSystemChallenge(String title, String description, ChallengeType type,
                                       Exercise exercise, MuscleGroup muscleGroup, String metric,
                                       Double targetValue, Integer rewardXp) {
        LocalDate startDate = LocalDate.now();
        LocalDate endDate = type == ChallengeType.WEEKLY ? startDate.plusWeeks(1) : startDate.plusMonths(1);

        Challenge challenge = Challenge.builder()
                .title(title)
                .description(description)
                .type(type)
                .scope(ChallengeScope.GLOBAL)
                .targetExercise(exercise)
                .targetMuscleGroup(muscleGroup)
                .targetMetric(metric)
                .targetValue(targetValue)
                .rewardXp(rewardXp)
                .startDate(startDate)
                .endDate(endDate)
                .isActive(true)
                .build();

        challengeRepository.save(challenge);
    }

    private boolean isVisibleTo(Challenge challenge, Long userId, Set<Long> friendIds, Set<Long> myOrgIds) {
        if (challenge.getScope() == ChallengeScope.ORGANIZATION) {
            return challenge.getOrganization() != null && myOrgIds.contains(challenge.getOrganization().getId());
        }
        if (challenge.getScope() != ChallengeScope.FRIENDS || challenge.getCreatedBy() == null) {
            return true;
        }
        Long creatorId = challenge.getCreatedBy().getId();
        return creatorId.equals(userId) || friendIds.contains(creatorId);
    }

    private void assertCanAccess(Challenge challenge, Long userId) {
        if (challenge.getScope() == ChallengeScope.ORGANIZATION) {
            if (challenge.getOrganization() == null
                    || !organizationMemberRepository.existsByOrganizationIdAndUserId(
                    challenge.getOrganization().getId(), userId)) {
                throw new ForbiddenException("Este desafío es privado para los miembros de la organización");
            }
            return;
        }
        if (challenge.getScope() != ChallengeScope.FRIENDS || challenge.getCreatedBy() == null) {
            return;
        }
        Long creatorId = challenge.getCreatedBy().getId();
        if (creatorId.equals(userId)
                || friendshipRepository.areFriends(userId, creatorId)
                || participantRepository.existsByChallengeIdAndUserId(challenge.getId(), userId)) {
            return;
        }
        throw new ForbiddenException("Este desafío es privado para amigos");
    }

    private List<ChallengeDTO> mapChallengeDTOs(List<Challenge> challenges, Long userId) {
        List<Long> ids = challenges.stream().map(Challenge::getId).toList();
        Map<Long, Integer> counts = new HashMap<>();
        for (Object[] row : participantRepository.countByChallengeIds(ids)) {
            counts.put((Long) row[0], ((Number) row[1]).intValue());
        }
        Map<Long, ChallengeParticipant> myParticipation = new HashMap<>();
        for (ChallengeParticipant cp : participantRepository.findByUserIdAndChallengeIdIn(userId, ids)) {
            myParticipation.put(cp.getChallenge().getId(), cp);
        }

        return challenges.stream()
                .map(c -> {
                    ChallengeParticipant mine = myParticipation.get(c.getId());
                    return buildDTO(c,
                            counts.getOrDefault(c.getId(), 0),
                            mine != null,
                            mine != null ? mine.getCurrentValue() : null,
                            mine != null ? Boolean.TRUE.equals(mine.getRewardClaimed()) : null);
                })
                .collect(Collectors.toList());
    }

    private ChallengeDTO toChallengeDTO(Challenge challenge, Long userId) {
        ChallengeParticipant mine = participantRepository
                .findByChallengeIdAndUserId(challenge.getId(), userId)
                .orElse(null);
        int participantCount = (int) participantRepository.countByChallengeId(challenge.getId());
        return buildDTO(challenge, participantCount, mine != null,
                mine != null ? mine.getCurrentValue() : null,
                mine != null ? Boolean.TRUE.equals(mine.getRewardClaimed()) : null);
    }

    private ChallengeDTO buildDTO(Challenge challenge, int participantCount, boolean joined,
                                  Double myProgress, Boolean rewardClaimed) {
        return ChallengeDTO.builder()
                .id(challenge.getId())
                .title(challenge.getTitle())
                .description(challenge.getDescription())
                .type(challenge.getType().name())
                .scope(challenge.getScope().name())
                .targetMetric(challenge.getTargetMetric())
                .targetMuscleGroup(challenge.getTargetMuscleGroup() != null ? challenge.getTargetMuscleGroup().name() : null)
                .targetExerciseName(challenge.getTargetExercise() != null ? challenge.getTargetExercise().getName() : null)
                .startDate(challenge.getStartDate())
                .endDate(challenge.getEndDate())
                .participantCount(participantCount)
                .joined(joined)
                .myProgress(myProgress)
                .organizationId(challenge.getOrganization() != null ? challenge.getOrganization().getId() : null)
                .organizationName(challenge.getOrganization() != null ? challenge.getOrganization().getName() : null)
                .teamMode(challenge.getTeamMode())
                .targetValue(challenge.getTargetValue())
                .rewardXp(challenge.getRewardXp())
                .rewardClaimed(rewardClaimed)
                .build();
    }
}
