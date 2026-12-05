package com.carvigym.api.organization.service;

import com.carvigym.api.chat.dto.ChatMessageDTO;
import com.carvigym.api.chat.service.ChatService;
import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.gamification.dto.StreakDTO;
import com.carvigym.api.gamification.service.StreakService;
import com.carvigym.api.organization.dto.*;
import com.carvigym.api.organization.entity.*;
import com.carvigym.api.organization.repository.*;
import com.carvigym.api.program.dto.GenerateProgramRequest;
import com.carvigym.api.program.dto.TrainingProgramDTO;
import com.carvigym.api.program.service.ProgramService;
import com.carvigym.api.routine.dto.RoutineCreateRequest;
import com.carvigym.api.routine.dto.RoutineDTO;
import com.carvigym.api.routine.entity.Routine;
import com.carvigym.api.routine.repository.RoutineRepository;
import com.carvigym.api.routine.service.RoutineService;
import com.carvigym.api.stats.dto.PersonalRecordDTO;
import com.carvigym.api.stats.dto.RecoveryDTO;
import com.carvigym.api.stats.service.RecoveryService;
import com.carvigym.api.stats.service.StatsService;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.wellness.dto.BodyMeasurementOverviewDTO;
import com.carvigym.api.wellness.dto.DailyWellnessDTO;
import com.carvigym.api.wellness.entity.DailyWellnessLog;
import com.carvigym.api.wellness.repository.DailyWellnessLogRepository;
import com.carvigym.api.wellness.service.BodyMeasurementService;
import com.carvigym.api.wellness.service.WellnessService;
import com.carvigym.api.workout.dto.WorkoutSummaryDTO;
import com.carvigym.api.workout.entity.Workout;
import com.carvigym.api.workout.repository.WorkoutRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.DayOfWeek;
import java.time.Duration;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.temporal.TemporalAdjusters;
import java.util.*;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class CoachingCrmService {

    private final OrganizationAccessGuard accessGuard;
    private final OrganizationMemberRepository memberRepository;
    private final GymCheckInRepository checkInRepository;
    private final CoachingNoteRepository noteRepository;
    private final CoachingNudgeRepository nudgeRepository;
    private final RoutineRepository routineRepository;
    private final RoutineService routineService;
    private final WorkoutRepository workoutRepository;
    private final DailyWellnessLogRepository wellnessLogRepository;
    private final WellnessService wellnessService;
    private final StatsService statsService;
    private final RecoveryService recoveryService;
    private final StreakService streakService;
    private final ChatService chatService;
    private final UserRepository userRepository;
    private final ProgramService programService;
    private final BodyMeasurementService bodyMeasurementService;
    private final OrganizationWaiverService waiverService;
    private final PtPackService ptPackService;
    private final OrganizationAuditService auditService;

    @Transactional(readOnly = true)
    public CoachingRosterDTO getRoster(User actor, Long orgId, Long coachUserIdFilter, String filter, String search) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.COACHING_CRM);

        List<OrganizationMember> allMembers = memberRepository.findByOrganizationIdOrderByJoinedAtAsc(orgId);
        LocalDateTime now = LocalDateTime.now();
        LocalDate today = LocalDate.now();
        LocalDateTime weekStart = today.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY)).atStartOfDay();
        LocalDateTime thirtyDaysAgo = now.minusDays(30);

        List<OrganizationMember> staffMembers = allMembers.stream()
                .filter(m -> m.getRole().canManageOperations() && m.getMembershipStatus().isStaffOperational())
                .toList();
        List<OrganizationMember> clients = allMembers.stream()
                .filter(m -> m.getRole() == OrganizationRole.MEMBER)
                .toList();

        Map<Long, Long> assignedCounts = new HashMap<>();
        for (OrganizationMember c : clients) {
            if (c.getAssignedCoach() != null) {
                assignedCounts.merge(c.getAssignedCoach().getId(), 1L, Long::sum);
            }
        }

        List<CoachingRosterDTO.CoachSummaryDTO> coaches = staffMembers.stream().map(s -> {
            long assigned = assignedCounts.getOrDefault(s.getUser().getId(), 0L);
            int cap = s.getCoachingCapacity() != null && s.getCoachingCapacity() > 0 ? s.getCoachingCapacity() : 25;
            double util = OrganizationAccessGuard.round1((assigned * 100.0) / cap);
            return CoachingRosterDTO.CoachSummaryDTO.builder()
                    .userId(s.getUser().getId())
                    .username(s.getUser().getUsername())
                    .displayName(OrganizationAccessGuard.displayName(s.getUser()))
                    .profileImageUrl(s.getUser().getProfileImageUrl())
                    .role(s.getRole().name())
                    .specialty(s.getCoachSpecialty())
                    .capacity(cap)
                    .assignedClients(assigned)
                    .utilizationPct(util)
                    .build();
        }).toList();

        List<Long> clientIds = clients.stream().map(c -> c.getUser().getId()).toList();
        Map<Long, Long> workoutsWeekMap = new HashMap<>();
        Map<Long, Long> workouts30dMap = new HashMap<>();
        Map<Long, LocalDateTime> lastWorkoutMap = new HashMap<>();
        Map<Long, LocalDateTime> lastCheckInMap = new HashMap<>();
        Map<Long, Long> checkIns30dMap = new HashMap<>();
        Map<Long, Long> pinnedNotesMap = new HashMap<>();
        Map<Long, Integer> todayReadinessMap = new HashMap<>();
        Map<Long, String> latestAssignedRoutineByClient = new HashMap<>();
        Map<Long, StreakDTO> streaks = streakService.getStreaks(clientIds);

        if (!clientIds.isEmpty()) {
            for (Object[] row : workoutRepository.summarizeFinishedByUsersBetween(clientIds, weekStart, weekStart.plusWeeks(1))) {
                workoutsWeekMap.put(((Number) row[0]).longValue(), ((Number) row[1]).longValue());
            }
            for (Object[] row : workoutRepository.summarizeFinishedByUsersSince(clientIds, thirtyDaysAgo)) {
                Long uid = ((Number) row[0]).longValue();
                workouts30dMap.put(uid, ((Number) row[1]).longValue());
                lastWorkoutMap.put(uid, (LocalDateTime) row[3]);
            }
            for (Object[] row : workoutRepository.findLastFinishedByUsers(clientIds)) {
                lastWorkoutMap.putIfAbsent(((Number) row[0]).longValue(), (LocalDateTime) row[1]);
            }
            for (Object[] row : checkInRepository.summarizeByUserSince(orgId, thirtyDaysAgo)) {
                Long uid = ((Number) row[0]).longValue();
                checkIns30dMap.put(uid, ((Number) row[2]).longValue());
                lastCheckInMap.put(uid, (LocalDateTime) row[1]);
            }
            for (Object[] row : checkInRepository.findLastCheckInEverByOrg(orgId)) {
                lastCheckInMap.putIfAbsent(((Number) row[0]).longValue(), (LocalDateTime) row[1]);
            }
            for (Object[] row : noteRepository.countPinnedByClients(orgId, clientIds)) {
                pinnedNotesMap.put(((Number) row[0]).longValue(), ((Number) row[1]).longValue());
            }
            List<Long> wellnessConsentedIds = clients.stream()
                    .filter(CoachingCrmService::hasCoachWellnessConsent)
                    .map(c -> c.getUser().getId())
                    .toList();
            if (!wellnessConsentedIds.isEmpty()) {
                for (DailyWellnessLog w : wellnessLogRepository.findByUserIdInAndWellbeingCheckInLoggedTrueAndLogDateBetween(
                        wellnessConsentedIds, today, today)) {
                    todayReadinessMap.put(w.getUser().getId(), WellnessService.computeReadinessScore(w));
                }
            }
            for (Routine r : routineRepository.findByCreatorIdsAndAssignedByOrgIdOrderByAssignedAtDesc(clientIds, orgId)) {
                latestAssignedRoutineByClient.putIfAbsent(r.getCreator().getId(), r.getName());
            }
        }

        String normalizedSearch = search != null && !search.isBlank() ? search.trim().toLowerCase(Locale.ROOT) : null;
        String normalizedFilter = filter != null ? filter.trim().toUpperCase(Locale.ROOT) : "ALL";

        boolean viewerIsAdmin = staff.getRole().canManageBillingAndSettings();
        List<CoachingRosterDTO.ClientRosterCardDTO> cards = new ArrayList<>();
        for (OrganizationMember c : clients) {
            Long uid = c.getUser().getId();
            Long assignedCoachId = c.getAssignedCoach() != null ? c.getAssignedCoach().getId() : null;
            boolean canSeeClientReadiness = viewerIsAdmin || actor.getId().equals(assignedCoachId);

            if (coachUserIdFilter != null && !coachUserIdFilter.equals(assignedCoachId)) continue;
            if ("MY_CLIENTS".equals(normalizedFilter) && !actor.getId().equals(assignedCoachId)) continue;
            if ("UNASSIGNED".equals(normalizedFilter) && assignedCoachId != null) continue;
            if (normalizedSearch != null) {
                String hay = (c.getUser().getUsername() + " " + OrganizationAccessGuard.displayName(c.getUser())
                        + " " + (c.getDepartment() != null ? c.getDepartment() : "")).toLowerCase(Locale.ROOT);
                if (!hay.contains(normalizedSearch)) continue;
            }

            long wkCount = workoutsWeekMap.getOrDefault(uid, 0L);
            long w30 = workouts30dMap.getOrDefault(uid, 0L);
            long c30 = checkIns30dMap.getOrDefault(uid, 0L);
            int targetWk = c.getTargetWorkoutsPerWeek() != null && c.getTargetWorkoutsPerWeek() > 0
                    ? c.getTargetWorkoutsPerWeek()
                    : (c.getUser().getWeeklyGoal() != null && c.getUser().getWeeklyGoal() > 0 ? c.getUser().getWeeklyGoal() : 3);
            int adherencePct = (int) Math.min(100, Math.round((wkCount * 100.0) / targetWk));

            LocalDateTime lastAct = latestOf(lastWorkoutMap.get(uid), lastCheckInMap.get(uid));
            int daysInactive = lastAct != null
                    ? (int) Math.max(0, Duration.between(lastAct, now).toDays())
                    : (int) Math.max(0, Duration.between(c.getJoinedAt(), now).toDays());
            OrganizationService.ChurnEvaluation churn = OrganizationService.evaluateChurnRisk(c, daysInactive, w30 + c30, now);

            if ("AT_RISK".equals(normalizedFilter) && churn.score() < 50) continue;

            String activeRoutineName = latestAssignedRoutineByClient.get(uid);

            cards.add(CoachingRosterDTO.ClientRosterCardDTO.builder()
                    .userId(uid)
                    .username(c.getUser().getUsername())
                    .displayName(OrganizationAccessGuard.displayName(c.getUser()))
                    .profileImageUrl(c.getUser().getProfileImageUrl())
                    .membershipStatus(c.getMembershipStatus())
                    .department(c.getDepartment())
                    .assignedCoachUserId(assignedCoachId)
                    .assignedCoachName(c.getAssignedCoach() != null ? OrganizationAccessGuard.displayName(c.getAssignedCoach()) : null)
                    .targetWorkoutsPerWeek(targetWk)
                    .workoutsThisWeek(wkCount)
                    .workoutsLast30d(w30)
                    .weeklyAdherencePct(adherencePct)
                    .currentStreak(streaks.get(uid).getCurrentStreak())
                    .latestReadinessScore(canSeeClientReadiness ? todayReadinessMap.get(uid) : null)
                    .lastWorkoutAt(lastWorkoutMap.get(uid))
                    .lastCoachCheckinAt(c.getLastCoachCheckinAt())
                    .pinnedNotesCount(pinnedNotesMap.getOrDefault(uid, 0L))
                    .activeAssignedRoutineName(activeRoutineName)
                    .churnRiskLevel(churn.level())
                    .churnRiskScore(churn.score())
                    .build());
        }

        return CoachingRosterDTO.builder()
                .organizationId(orgId)
                .coaches(coaches)
                .clients(cards)
                .build();
    }

    @Transactional
    public OrganizationMemberDTO assignCoach(User actor, Long orgId, Long clientUserId, AssignCoachRequest req) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.COACHING_CRM);

        OrganizationMember client = requireActiveMemberClient(orgId, clientUserId);
        Long desiredCoachId = req != null ? req.getCoachUserId() : null;

        if (!staff.getRole().canManageBillingAndSettings()) {
            // A COACH can only self-assign an unassigned client or unassign themselves
            Long currentCoachId = client.getAssignedCoach() != null ? client.getAssignedCoach().getId() : null;
            if (desiredCoachId != null) {
                if (!desiredCoachId.equals(actor.getId())) {
                    throw new ForbiddenException("Un entrenador solo puede asignarse clientes a sí mismo.");
                }
                if (currentCoachId != null && !currentCoachId.equals(actor.getId())) {
                    throw new ForbiddenException("Este cliente ya está asignado a otro entrenador.");
                }
            } else if (currentCoachId != null && !currentCoachId.equals(actor.getId())) {
                throw new ForbiddenException("Solo dirección o el entrenador asignado pueden desasignar este cliente.");
            }
        }

        if (desiredCoachId == null) {
            client.setAssignedCoach(null);
        } else {
            OrganizationMember coachMember = memberRepository.findByOrganizationIdAndUserId(orgId, desiredCoachId)
                    .filter(m -> m.getRole().canManageOperations() && m.getMembershipStatus().isStaffOperational())
                    .orElseThrow(() -> new BadRequestException("El entrenador indicado no pertenece al equipo activo de este club."));

            boolean alreadyAssignedToSame = client.getAssignedCoach() != null
                    && client.getAssignedCoach().getId().equals(desiredCoachId);
            if (!alreadyAssignedToSame) {
                long currentLoad = memberRepository.countAssignedClients(orgId, desiredCoachId);
                int cap = coachMember.getCoachingCapacity() != null && coachMember.getCoachingCapacity() > 0
                        ? coachMember.getCoachingCapacity() : 25;
                if (currentLoad >= cap) {
                    throw new BadRequestException("Este entrenador ha alcanzado su capacidad máxima de clientes (" + cap + ").");
                }
            }
            client.setAssignedCoach(coachMember.getUser());
        }
        client.setLastCoachCheckinAt(LocalDateTime.now());
        memberRepository.save(client);

        auditService.record(org, actor, "COACH_ASSIGNED", "MEMBER", clientUserId,
                desiredCoachId != null
                        ? "Asignado entrenador #" + desiredCoachId + " a " + OrganizationAccessGuard.displayName(client.getUser())
                        : "Desasignado entrenador de " + OrganizationAccessGuard.displayName(client.getUser()),
                Map.of("coachUserId", desiredCoachId != null ? desiredCoachId : 0L));

        return OrganizationMemberDTO.builder()
                .userId(client.getUser().getId())
                .username(client.getUser().getUsername())
                .displayName(OrganizationAccessGuard.displayName(client.getUser()))
                .profileImageUrl(client.getUser().getProfileImageUrl())
                .role(client.getRole())
                .membershipStatus(client.getMembershipStatus())
                .planName(client.getPlanName())
                .monthlyPriceEur(staff.getRole().canManageBillingAndSettings() ? client.getMonthlyPriceEur() : null)
                .department(client.getDepartment())
                .renewalDate(client.getRenewalDate())
                .joinedAt(client.getJoinedAt())
                .lastOutreachAt(client.getLastOutreachAt())
                .lastCoachCheckinAt(client.getLastCoachCheckinAt())
                .assignedCoachUserId(client.getAssignedCoach() != null ? client.getAssignedCoach().getId() : null)
                .assignedCoachName(client.getAssignedCoach() != null ? OrganizationAccessGuard.displayName(client.getAssignedCoach()) : null)
                .targetWorkoutsPerWeek(client.getTargetWorkoutsPerWeek())
                .shareWellnessWithCoach(hasCoachWellnessConsent(client))
                .parqClearanceStatus(client.getParqClearanceStatus())
                .ptCreditsRemaining(client.getPtCreditsRemaining())
                .build();
    }

    @Transactional(readOnly = true)
    public ClientDossierDTO getClientDossier(User actor, Long orgId, Long clientUserId) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.COACHING_CRM);

        OrganizationMember client = requireClientInOrg(staff, orgId, clientUserId, false);
        User clientUser = client.getUser();
        LocalDate today = LocalDate.now();

        List<WorkoutSummaryDTO> recentWorkouts = workoutRepository
                .findCompletedByUserId(clientUserId, PageRequest.of(0, 10)).getContent().stream()
                .map(CoachingCrmService::toWorkoutSummary)
                .toList();

        List<PersonalRecordDTO> prs = statsService.getPersonalRecords(clientUserId).stream().limit(10).toList();
        boolean wellnessConsent = hasCoachWellnessConsent(client);
        RecoveryDTO recovery = recoveryService.getRecovery(clientUserId, wellnessConsent);

        // Strictly filter to wellbeingCheckInLogged == true rows when consented!
        List<DailyWellnessDTO> wellness7d = wellnessConsent
                ? wellnessLogRepository
                        .findByUserIdInAndWellbeingCheckInLoggedTrueAndLogDateBetween(
                                List.of(clientUserId), today.minusDays(6), today).stream()
                        .sorted(Comparator.comparing(DailyWellnessLog::getLogDate))
                        .map(WellnessService::toDTO)
                        .toList()
                : List.of();

        BodyMeasurementOverviewDTO measurements = wellnessConsent
                ? bodyMeasurementService.getOverviewByUserId(clientUserId) : null;
        TrainingProgramDTO activeProgram = programService.getActiveProgram(clientUser).orElse(null);
        Optional<MemberWaiverAcceptance> latestWaiver = waiverService.getLatestAcceptance(orgId, clientUserId);
        List<PtSessionPackDTO> activePtPacks = org.effectiveSubscriptionTier().includes(OrganizationFeature.PT_SESSION_PACKS)
                ? ptPackService.getActivePacksForClient(orgId, clientUserId, staff.getRole().canManageBillingAndSettings())
                : List.of();
        MemberCheckInAnalyticsDTO checkInAnalytics = ptPackService.buildCheckInAnalytics(orgId, clientUserId);

        List<ClientDossierDTO.AssignedRoutineAdherenceDTO> assignedRoutines =
                buildAssignedRoutineAdherence(clientUserId, orgId, today);

        List<CoachingNoteDTO> notes = noteRepository
                .findByOrganizationIdAndClientIdOrderByPinnedDescCreatedAtDesc(orgId, clientUserId).stream()
                .map(CoachingCrmService::toNoteDTO)
                .toList();

        List<CoachingNudgeDTO> nudges = nudgeRepository
                .findTop15ByOrganizationIdAndClientIdOrderByCreatedAtDesc(orgId, clientUserId).stream()
                .map(CoachingCrmService::toNudgeDTO)
                .toList();

        StreakDTO streak = streakService.getStreak(clientUserId);

        String waiverStatus = client.getParqClearanceStatus() != null
                ? client.getParqClearanceStatus()
                : (latestWaiver.map(MemberWaiverAcceptance::getClearanceStatus).orElse("PENDING"));

        return ClientDossierDTO.builder()
                .organizationId(orgId)
                .userId(clientUserId)
                .username(clientUser.getUsername())
                .displayName(OrganizationAccessGuard.displayName(clientUser))
                .profileImageUrl(clientUser.getProfileImageUrl())
                .fitnessGoal(clientUser.getFitnessGoal())
                .experienceLevel(clientUser.getExperienceLevel())
                .membershipStatus(client.getMembershipStatus())
                .department(client.getDepartment())
                .assignedCoachUserId(client.getAssignedCoach() != null ? client.getAssignedCoach().getId() : null)
                .assignedCoachName(client.getAssignedCoach() != null ? OrganizationAccessGuard.displayName(client.getAssignedCoach()) : null)
                .targetWorkoutsPerWeek(client.getTargetWorkoutsPerWeek())
                .targetWeightKg(client.getTargetWeightKg())
                .targetCalories(client.getTargetCalories())
                .targetProteinG(client.getTargetProteinG())
                .bodyGoalSummary(client.getBodyGoalSummary())
                .goalTargetDate(client.getGoalTargetDate())
                .lastCoachCheckinAt(client.getLastCoachCheckinAt())
                .currentStreak(streak.getCurrentStreak())
                .wellnessConsentGranted(wellnessConsent)
                .waiverStatus(waiverStatus)
                .parqRiskFlagged(latestWaiver.map(a -> Boolean.TRUE.equals(a.getParqFlagged())).orElse(false))
                .emergencyContactName(client.getEmergencyContactName())
                .emergencyContactPhone(client.getEmergencyContactPhone())
                .emergencyContactRelation(client.getEmergencyContactRelation())
                .ptCreditsRemaining(client.getPtCreditsRemaining() != null ? client.getPtCreditsRemaining() : 0)
                .activePtPacks(activePtPacks)
                .activeProgram(activeProgram)
                .bodyMeasurements(measurements)
                .checkInAnalytics(checkInAnalytics)
                .recentWorkouts(recentWorkouts)
                .personalRecords(prs)
                .recovery(recovery)
                .recentWellness7d(wellness7d)
                .assignedRoutines(assignedRoutines)
                .notes(notes)
                .recentNudges(nudges)
                .build();
    }

    @Transactional
    public ClientDossierDTO updateClientGoals(User actor, Long orgId, Long clientUserId, UpdateClientGoalsRequest req) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.COACHING_CRM);

        OrganizationMember client = requireClientInOrg(staff, orgId, clientUserId, false);
        Set<String> clearSet = req.getClearFields() != null
                ? req.getClearFields().stream()
                        .filter(Objects::nonNull)
                        .map(s -> s.trim().toLowerCase(Locale.ROOT))
                        .collect(Collectors.toSet())
                : Set.of();

        if (clearSet.contains("targetworkoutsperweek")) {
            client.setTargetWorkoutsPerWeek(null);
        } else if (req.getTargetWorkoutsPerWeek() != null) {
            client.setTargetWorkoutsPerWeek(req.getTargetWorkoutsPerWeek());
            User u = client.getUser();
            u.setWeeklyGoal(Math.max(1, Math.min(7, req.getTargetWorkoutsPerWeek())));
            userRepository.save(u);
        }
        if (clearSet.contains("targetweightkg")) client.setTargetWeightKg(null);
        else if (req.getTargetWeightKg() != null) client.setTargetWeightKg(req.getTargetWeightKg());

        if (clearSet.contains("targetcalories")) client.setTargetCalories(null);
        else if (req.getTargetCalories() != null) client.setTargetCalories(req.getTargetCalories());

        if (clearSet.contains("targetproteing")) client.setTargetProteinG(null);
        else if (req.getTargetProteinG() != null) client.setTargetProteinG(req.getTargetProteinG());

        if (clearSet.contains("bodygoalsummary")) client.setBodyGoalSummary(null);
        else if (req.getBodyGoalSummary() != null) client.setBodyGoalSummary(OrganizationAccessGuard.trimOrNull(req.getBodyGoalSummary()));

        if (clearSet.contains("goaltargetdate")) client.setGoalTargetDate(null);
        else if (req.getGoalTargetDate() != null) client.setGoalTargetDate(req.getGoalTargetDate());

        client.setLastCoachCheckinAt(LocalDateTime.now());
        memberRepository.saveAndFlush(client);

        // If coach cleared calorie/protein override, recalculate today's wellness log back to User custom/auto target!
        if (clearSet.contains("targetcalories") || clearSet.contains("targetproteing")) {
            wellnessService.recalculateTodayTargetsIfPresent(client.getUser());
        } else {
            // Patch existing today's wellness log ONLY IF IT ALREADY EXISTS (never create an empty row!)
            wellnessService.patchTodayLogWithCoachTargetsIfPresent(clientUserId, req.getTargetCalories(), req.getTargetProteinG());
        }

        return getClientDossier(actor, orgId, clientUserId);
    }

    @Transactional(readOnly = true)
    public List<CoachingNoteDTO> listNotes(User actor, Long orgId, Long clientUserId) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        accessGuard.requireFeature(staff.getOrganization(), OrganizationFeature.COACHING_CRM);

        if (clientUserId != null) {
            requireClientInOrg(staff, orgId, clientUserId, false);
            return noteRepository.findByOrganizationIdAndClientIdOrderByPinnedDescCreatedAtDesc(orgId, clientUserId)
                    .stream().map(CoachingCrmService::toNoteDTO).toList();
        }
        List<CoachingNote> all = noteRepository.findByOrganizationIdOrderByPinnedDescCreatedAtDesc(orgId);
        if (!staff.getRole().canManageBillingAndSettings()) {
            Set<Long> myClientIds = memberRepository.findByOrganizationIdOrderByJoinedAtAsc(orgId).stream()
                    .filter(m -> m.getAssignedCoach() != null && m.getAssignedCoach().getId().equals(actor.getId()))
                    .map(m -> m.getUser().getId())
                    .collect(Collectors.toSet());
            all = all.stream()
                    .filter(n -> myClientIds.contains(n.getClient().getId()) || n.getAuthor().getId().equals(actor.getId()))
                    .toList();
        }
        return all.stream().map(CoachingCrmService::toNoteDTO).toList();
    }

    @Transactional
    public CoachingNoteDTO createNote(User actor, Long orgId, CreateCoachingNoteRequest req) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.COACHING_CRM);

        OrganizationMember client = requireClientInOrg(staff, orgId, req.getClientUserId(), false);
        if (req.getRelatedWorkoutId() != null) {
            Workout w = workoutRepository.findById(req.getRelatedWorkoutId())
                    .orElseThrow(() -> new ResourceNotFoundException("Entrenamiento relacionado no encontrado"));
            if (!w.getUser().getId().equals(client.getUser().getId())) {
                throw new BadRequestException("El entrenamiento indicado no pertenece a este cliente.");
            }
        }
        LocalDateTime now = LocalDateTime.now();
        CoachingNote note = CoachingNote.builder()
                .organization(org)
                .client(client.getUser())
                .author(actor)
                .category(req.getCategory() != null ? req.getCategory().trim().toUpperCase(Locale.ROOT) : "GENERAL")
                .visibility(req.getVisibility() != null ? req.getVisibility().trim().toUpperCase(Locale.ROOT) : "STAFF_ONLY")
                .content(req.getContent().trim())
                .pinned(Boolean.TRUE.equals(req.getPinned()))
                .relatedWorkoutId(req.getRelatedWorkoutId())
                .createdAt(now)
                .updatedAt(now)
                .build();
        note = noteRepository.save(note);

        client.setLastCoachCheckinAt(now);
        memberRepository.save(client);

        return toNoteDTO(note);
    }

    @Transactional
    public CoachingNoteDTO updateNote(User actor, Long orgId, Long noteId, UpdateCoachingNoteRequest req) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        accessGuard.requireFeature(staff.getOrganization(), OrganizationFeature.COACHING_CRM);

        CoachingNote note = noteRepository.findByIdAndOrganizationId(noteId, orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Nota de coaching no encontrada"));
        boolean isAuthor = note.getAuthor().getId().equals(actor.getId());
        if (!isAuthor && !staff.getRole().canManageBillingAndSettings()) {
            throw new ForbiddenException("Solo el autor o la dirección pueden editar esta nota.");
        }
        if (req.getCategory() != null) note.setCategory(req.getCategory().trim().toUpperCase(Locale.ROOT));
        if (req.getVisibility() != null) note.setVisibility(req.getVisibility().trim().toUpperCase(Locale.ROOT));
        if (req.getContent() != null && !req.getContent().isBlank()) note.setContent(req.getContent().trim());
        if (req.getPinned() != null) note.setPinned(req.getPinned());
        note.setUpdatedAt(LocalDateTime.now());
        note = noteRepository.save(note);
        return toNoteDTO(note);
    }

    @Transactional
    public void deleteNote(User actor, Long orgId, Long noteId) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        accessGuard.requireFeature(staff.getOrganization(), OrganizationFeature.COACHING_CRM);

        CoachingNote note = noteRepository.findByIdAndOrganizationId(noteId, orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Nota de coaching no encontrada"));
        boolean isAuthor = note.getAuthor().getId().equals(actor.getId());
        if (!isAuthor && !staff.getRole().canManageBillingAndSettings()) {
            throw new ForbiddenException("Solo el autor o la dirección pueden eliminar esta nota.");
        }
        noteRepository.delete(note);
    }

    @Transactional
    public CoachingNudgeDTO sendNudge(User actor, Long orgId, Long clientUserId, CreateCoachingNudgeRequest req) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.COACHING_CRM);

        OrganizationMember client = requireClientInOrg(staff, orgId, clientUserId, false);
        if (clientUserId.equals(actor.getId())) {
            throw new BadRequestException("No puedes enviarte un nudge a ti mismo.");
        }

        String nudgeType = req.getNudgeType() != null ? req.getNudgeType().trim().toUpperCase(Locale.ROOT) : "CHECKIN";
        String prefix = "[" + org.getName() + " · Coach] ";
        String chatBody = prefix + req.getMessage().trim();
        if (chatBody.length() > ChatService.MAX_MESSAGE_LENGTH) {
            chatBody = chatBody.substring(0, ChatService.MAX_MESSAGE_LENGTH);
        }

        // Real STOMP push via ChatService
        ChatMessageDTO sentMsg = chatService.sendMessage(actor.getId(), clientUserId, chatBody);

        LocalDateTime now = LocalDateTime.now();
        CoachingNudge nudge = CoachingNudge.builder()
                .organization(org)
                .client(client.getUser())
                .sender(actor)
                .nudgeType(nudgeType)
                .message(req.getMessage().trim())
                .chatMessageId(sentMsg.getId())
                .createdAt(now)
                .build();
        nudge = nudgeRepository.save(nudge);

        client.setLastCoachCheckinAt(now);
        client.setLastOutreachAt(now);
        memberRepository.save(client);

        return toNudgeDTO(nudge);
    }

    @Transactional
    public TrainingProgramDTO assignProgram(User actor, Long orgId, Long clientUserId, GenerateProgramRequest req) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.COACHING_CRM);

        OrganizationMember client = requireClientInOrg(staff, orgId, clientUserId, true);
        TrainingProgramDTO program = programService.generateProgramForUser(client.getUser(), req, org, actor);

        LocalDateTime now = LocalDateTime.now();
        client.setLastCoachCheckinAt(now);
        memberRepository.save(client);

        if (!clientUserId.equals(actor.getId())) {
            String noteSuffix = req.getCoachNote() != null && !req.getCoachNote().isBlank()
                    ? " · Nota: " + req.getCoachNote().trim() : "";
            String msg = "[" + org.getName() + " · Coach] Te he asignado un nuevo mesociclo periodizado: \""
                    + program.getName() + "\" (" + program.getDurationWeeks() + " semanas · "
                    + program.getDaysPerWeek() + " días/sem)" + noteSuffix;
            if (msg.length() > ChatService.MAX_MESSAGE_LENGTH) {
                msg = msg.substring(0, ChatService.MAX_MESSAGE_LENGTH);
            }
            chatService.sendMessage(actor.getId(), clientUserId, msg);
        }

        return program;
    }

    @Transactional(readOnly = true)
    public List<RoutineDTO> listClubTemplates(User actor, Long orgId) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        accessGuard.requireFeature(staff.getOrganization(), OrganizationFeature.CLUB_TEMPLATES);

        return routineRepository.findByOrganizationIdAndIsClubTemplateTrueOrderByCreatedAtDesc(orgId).stream()
                .map(RoutineService::toDTO)
                .toList();
    }

    @Transactional
    public RoutineDTO createClubTemplate(User actor, Long orgId, RoutineCreateRequest req) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.CLUB_TEMPLATES);

        Routine template = Routine.builder()
                .creator(actor)
                .organization(org)
                .isClubTemplate(true)
                .isPublic(false)
                .name(req.getName().trim())
                .description(req.getDescription() != null ? OrganizationAccessGuard.clamp(req.getDescription().trim(), 500) : null)
                .build();
        template.setExercises(routineService.buildRoutineExercises(template, req.getExercises(), actor.getId(), true));
        template = routineRepository.save(template);
        return RoutineService.toDTO(template);
    }

    @Transactional(readOnly = true)
    public CoachingAnalyticsDTO getAnalytics(User actor, Long orgId) {
        OrganizationMember admin = accessGuard.requireAdmin(orgId, actor.getId());
        Organization org = admin.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.COACHING_CRM);

        LocalDateTime now = LocalDateTime.now();
        LocalDateTime thirtyDaysAgo = now.minusDays(30);
        List<OrganizationMember> all = memberRepository.findByOrganizationIdOrderByJoinedAtAsc(orgId);
        List<OrganizationMember> clients = all.stream().filter(m -> m.getRole() == OrganizationRole.MEMBER).toList();
        List<OrganizationMember> staffMembers = all.stream()
                .filter(m -> m.getRole().canManageOperations() && m.getMembershipStatus().isStaffOperational())
                .toList();

        List<Long> clientIds = clients.stream().map(c -> c.getUser().getId()).toList();
        Map<Long, Long> workouts30d = new HashMap<>();
        Map<Long, LocalDateTime> lastWorkout = new HashMap<>();
        Map<Long, Long> checkIns30d = new HashMap<>();
        Map<Long, LocalDateTime> lastCheckIn = new HashMap<>();
        if (!clientIds.isEmpty()) {
            for (Object[] row : workoutRepository.summarizeFinishedByUsersSince(clientIds, thirtyDaysAgo)) {
                Long uid = ((Number) row[0]).longValue();
                workouts30d.put(uid, ((Number) row[1]).longValue());
                lastWorkout.put(uid, (LocalDateTime) row[3]);
            }
            for (Object[] row : workoutRepository.findLastFinishedByUsers(clientIds)) {
                lastWorkout.putIfAbsent(((Number) row[0]).longValue(), (LocalDateTime) row[1]);
            }
            for (Object[] row : checkInRepository.summarizeByUserSince(orgId, thirtyDaysAgo)) {
                Long uid = ((Number) row[0]).longValue();
                checkIns30d.put(uid, ((Number) row[2]).longValue());
                lastCheckIn.put(uid, (LocalDateTime) row[1]);
            }
            for (Object[] row : checkInRepository.findLastCheckInEverByOrg(orgId)) {
                lastCheckIn.putIfAbsent(((Number) row[0]).longValue(), (LocalDateTime) row[1]);
            }
        }

        Map<Long, Long> notesByAuthor = new HashMap<>();
        for (Object[] row : noteRepository.countByAuthorSince(orgId, thirtyDaysAgo)) {
            notesByAuthor.put(((Number) row[0]).longValue(), ((Number) row[1]).longValue());
        }
        Map<Long, Long> nudgesBySender = new HashMap<>();
        for (Object[] row : nudgeRepository.countBySenderSince(orgId, thirtyDaysAgo)) {
            nudgesBySender.put(((Number) row[0]).longValue(), ((Number) row[1]).longValue());
        }

        long coachedTotal = 0, coachedRetained = 0, coachedWorkoutsSum = 0;
        long uncoachedTotal = 0, uncoachedRetained = 0, uncoachedWorkoutsSum = 0;
        Map<Long, List<OrganizationMember>> clientsByCoach = new HashMap<>();

        for (OrganizationMember c : clients) {
            long w = workouts30d.getOrDefault(c.getUser().getId(), 0L);
            boolean retained = c.getMembershipStatus().canCheckIn();
            if (c.getAssignedCoach() != null) {
                coachedTotal++;
                if (retained) coachedRetained++;
                coachedWorkoutsSum += w;
                clientsByCoach.computeIfAbsent(c.getAssignedCoach().getId(), k -> new ArrayList<>()).add(c);
            } else {
                uncoachedTotal++;
                if (retained) uncoachedRetained++;
                uncoachedWorkoutsSum += w;
            }
        }

        double coachedRetPct = coachedTotal == 0 ? 0.0 : OrganizationAccessGuard.round1((coachedRetained * 100.0) / coachedTotal);
        double uncoachedRetPct = uncoachedTotal == 0 ? 0.0 : OrganizationAccessGuard.round1((uncoachedRetained * 100.0) / uncoachedTotal);
        double lift = (coachedTotal > 0 && uncoachedTotal > 0) ? OrganizationAccessGuard.round1(coachedRetPct - uncoachedRetPct) : 0.0;

        List<CoachingAnalyticsDTO.TrainerUtilizationDTO> trainers = staffMembers.stream().map(s -> {
            Long sid = s.getUser().getId();
            List<OrganizationMember> assigned = clientsByCoach.getOrDefault(sid, List.of());
            int cap = s.getCoachingCapacity() != null && s.getCoachingCapacity() > 0 ? s.getCoachingCapacity() : 25;
            double avgW = assigned.isEmpty() ? 0.0
                    : OrganizationAccessGuard.round1(assigned.stream()
                    .mapToLong(c -> workouts30d.getOrDefault(c.getUser().getId(), 0L)).average().orElse(0.0));
            long atRisk = assigned.stream().filter(c -> {
                Long uid = c.getUser().getId();
                LocalDateTime lastAct = latestOf(lastWorkout.get(uid), lastCheckIn.get(uid));
                int daysInactive = lastAct != null
                        ? (int) Math.max(0, Duration.between(lastAct, now).toDays())
                        : (int) Math.max(0, Duration.between(c.getJoinedAt(), now).toDays());
                return OrganizationService.evaluateChurnRisk(c, daysInactive,
                        workouts30d.getOrDefault(uid, 0L) + checkIns30d.getOrDefault(uid, 0L), now).score() >= 50;
            }).count();
            return CoachingAnalyticsDTO.TrainerUtilizationDTO.builder()
                    .coachUserId(sid)
                    .coachName(OrganizationAccessGuard.displayName(s.getUser()))
                    .specialty(s.getCoachSpecialty())
                    .assignedClients(assigned.size())
                    .capacity(cap)
                    .utilizationPct(OrganizationAccessGuard.round1((assigned.size() * 100.0) / cap))
                    .avgClientWorkouts30d(avgW)
                    .atRiskClients(atRisk)
                    .notesLast30d(notesByAuthor.getOrDefault(sid, 0L))
                    .nudgesLast30d(nudgesBySender.getOrDefault(sid, 0L))
                    .build();
        }).toList();

        return CoachingAnalyticsDTO.builder()
                .organizationId(orgId)
                .coachedMemberCount(coachedTotal)
                .uncoachedMemberCount(uncoachedTotal)
                .coachedRetentionPct(coachedRetPct)
                .uncoachedRetentionPct(uncoachedRetPct)
                .retentionLiftPct(lift)
                .coachedAvgWorkouts30d(coachedTotal == 0 ? 0.0 : OrganizationAccessGuard.round1((double) coachedWorkoutsSum / coachedTotal))
                .uncoachedAvgWorkouts30d(uncoachedTotal == 0 ? 0.0 : OrganizationAccessGuard.round1((double) uncoachedWorkoutsSum / uncoachedTotal))
                .trainers(trainers)
                .build();
    }

    @Transactional
    public CoachingRosterDTO.CoachSummaryDTO updateCoachProfile(User actor, Long orgId, Long coachUserId,
                                                                UpdateCoachProfileRequest req) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        accessGuard.requireFeature(staff.getOrganization(), OrganizationFeature.COACHING_CRM);
        if (!coachUserId.equals(actor.getId()) && !staff.getRole().canManageBillingAndSettings()) {
            throw new ForbiddenException("Solo dirección puede editar el perfil de otro entrenador.");
        }
        OrganizationMember targetCoach = memberRepository.findByOrganizationIdAndUserId(orgId, coachUserId)
                .filter(m -> m.getRole().canManageOperations() && m.getMembershipStatus() != MembershipStatus.LEFT)
                .orElseThrow(() -> new ResourceNotFoundException("Entrenador no encontrado en este club."));

        // Block ADMIN from editing OWNER or another ADMIN's coaching profile!
        if (!coachUserId.equals(actor.getId()) && staff.getRole() == OrganizationRole.ADMIN
                && (targetCoach.getRole() == OrganizationRole.OWNER || targetCoach.getRole() == OrganizationRole.ADMIN)) {
            throw new ForbiddenException("Solo el propietario principal puede editar el perfil de dirección o administradores.");
        }

        if (req.getCoachSpecialty() != null) {
            targetCoach.setCoachSpecialty(OrganizationAccessGuard.trimOrNull(req.getCoachSpecialty()));
        }
        if (req.getCoachingCapacity() != null) {
            targetCoach.setCoachingCapacity(req.getCoachingCapacity());
        }
        memberRepository.save(targetCoach);

        long assigned = memberRepository.countAssignedClients(orgId, coachUserId);
        int cap = targetCoach.getCoachingCapacity() != null ? targetCoach.getCoachingCapacity() : 25;
        return CoachingRosterDTO.CoachSummaryDTO.builder()
                .userId(targetCoach.getUser().getId())
                .username(targetCoach.getUser().getUsername())
                .displayName(OrganizationAccessGuard.displayName(targetCoach.getUser()))
                .profileImageUrl(targetCoach.getUser().getProfileImageUrl())
                .role(targetCoach.getRole().name())
                .specialty(targetCoach.getCoachSpecialty())
                .capacity(cap)
                .assignedClients(assigned)
                .utilizationPct(OrganizationAccessGuard.round1((assigned * 100.0) / cap))
                .build();
    }

    @Transactional(readOnly = true)
    public MyCoachingPlanDTO getMyPlan(User user, Long orgId) {
        OrganizationMember member = accessGuard.requireMember(orgId, user.getId());
        return buildMyCoachingPlan(member);
    }

    /** Nullable summary embedded in OrganizationDetailDTO when the member has coaching data. */
    @Transactional(readOnly = true)
    public MyCoachingPlanDTO getMyPlanOrNull(OrganizationMember member) {
        MyCoachingPlanDTO plan = buildMyCoachingPlan(member);
        boolean hasAny = plan.getCoachUserId() != null
                || !plan.getAssignedRoutines().isEmpty()
                || !plan.getSharedNotes().isEmpty()
                || !plan.getRecentNudges().isEmpty()
                || plan.getTargetWorkoutsPerWeek() != null
                || plan.getTargetCalories() != null
                || plan.getTargetProteinG() != null
                || plan.getBodyGoalSummary() != null;
        return hasAny ? plan : null;
    }

    private MyCoachingPlanDTO buildMyCoachingPlan(OrganizationMember member) {
        Long orgId = member.getOrganization().getId();
        Long userId = member.getUser().getId();
        User coach = member.getAssignedCoach();
        String coachSpecialty = null;
        if (coach != null) {
            coachSpecialty = memberRepository.findByOrganizationIdAndUserId(orgId, coach.getId())
                    .map(OrganizationMember::getCoachSpecialty)
                    .orElse(null);
        }

        List<ClientDossierDTO.AssignedRoutineAdherenceDTO> routines =
                buildAssignedRoutineAdherence(userId, orgId, LocalDate.now());

        // CRITICAL privacy rule: clients ONLY ever see SHARED_WITH_CLIENT notes, NEVER STAFF_ONLY notes!
        List<CoachingNoteDTO> sharedNotes = noteRepository
                .findByOrganizationIdAndClientIdAndVisibilityOrderByPinnedDescCreatedAtDesc(
                        orgId, userId, "SHARED_WITH_CLIENT").stream()
                .map(CoachingCrmService::toNoteDTO)
                .toList();

        List<CoachingNudgeDTO> nudges = nudgeRepository
                .findTop15ByOrganizationIdAndClientIdOrderByCreatedAtDesc(orgId, userId).stream()
                .map(CoachingCrmService::toNudgeDTO)
                .toList();

        return MyCoachingPlanDTO.builder()
                .organizationId(orgId)
                .coachUserId(coach != null ? coach.getId() : null)
                .coachName(coach != null ? OrganizationAccessGuard.displayName(coach) : null)
                .coachSpecialty(coachSpecialty)
                .coachAvatarUrl(coach != null ? coach.getProfileImageUrl() : null)
                .targetWorkoutsPerWeek(member.getTargetWorkoutsPerWeek())
                .targetWeightKg(member.getTargetWeightKg())
                .targetCalories(member.getTargetCalories())
                .targetProteinG(member.getTargetProteinG())
                .bodyGoalSummary(member.getBodyGoalSummary())
                .goalTargetDate(member.getGoalTargetDate())
                .lastCoachCheckinAt(member.getLastCoachCheckinAt())
                .assignedRoutines(routines)
                .sharedNotes(sharedNotes)
                .recentNudges(nudges)
                .build();
    }

    private List<ClientDossierDTO.AssignedRoutineAdherenceDTO> buildAssignedRoutineAdherence(
            Long userId, Long orgId, LocalDate today) {
        List<Routine> assigned = routineRepository.findByCreatorIdAndAssignedByOrgIdOrderByAssignedAtDesc(userId, orgId);
        if (assigned.isEmpty()) return List.of();

        LocalDateTime weekStart = today.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY)).atStartOfDay();
        LocalDateTime weekEnd = weekStart.plusWeeks(1);
        LocalDateTime thirtyDaysAgo = LocalDateTime.now().minusDays(30);
        List<Long> routineIds = assigned.stream().map(Routine::getId).toList();

        Map<Long, Long> weekMap = new HashMap<>();
        for (Object[] row : workoutRepository.countFinishedByRoutinesBetween(userId, routineIds, weekStart, weekEnd)) {
            weekMap.put(((Number) row[0]).longValue(), ((Number) row[1]).longValue());
        }
        Map<Long, Long> monthMap = new HashMap<>();
        for (Object[] row : workoutRepository.countFinishedByRoutinesBetween(userId, routineIds, thirtyDaysAgo, weekEnd)) {
            monthMap.put(((Number) row[0]).longValue(), ((Number) row[1]).longValue());
        }

        return assigned.stream().map(r -> {
            int target = r.getTargetDaysPerWeek() != null && r.getTargetDaysPerWeek() > 0 ? r.getTargetDaysPerWeek() : 3;
            long completedWeek = weekMap.getOrDefault(r.getId(), 0L);
            long completed30d = monthMap.getOrDefault(r.getId(), 0L);
            int pct = (int) Math.min(100, Math.round((completedWeek * 100.0) / target));
            return ClientDossierDTO.AssignedRoutineAdherenceDTO.builder()
                    .routine(RoutineService.toDTO(r))
                    .targetDaysPerWeek(target)
                    .completedThisWeek(completedWeek)
                    .completedLast30d(completed30d)
                    .weeklyAdherencePct(pct)
                    .build();
        }).toList();
    }

    private static boolean hasCoachWellnessConsent(OrganizationMember member) {
        return Boolean.TRUE.equals(member.getShareWellnessWithCoach())
                || Boolean.TRUE.equals(member.getShareWellnessAggregate());
    }

    private OrganizationMember requireActiveMemberClient(Long orgId, Long clientUserId) {
        OrganizationMember client = memberRepository.findByOrganizationIdAndUserId(orgId, clientUserId)
                .filter(m -> m.getMembershipStatus() != MembershipStatus.LEFT)
                .orElseThrow(() -> new ResourceNotFoundException("Cliente no encontrado en esta organización."));
        if (client.getRole() != OrganizationRole.MEMBER) {
            throw new ForbiddenException("Solo se puede gestionar como cliente a socios estándar del club.");
        }
        if (!client.getMembershipStatus().canCheckIn()) {
            throw new ForbiddenException("La membresía del socio no está activa para seguimiento de coaching.");
        }
        return client;
    }

    private OrganizationMember requireClientInOrg(OrganizationMember staff, Long orgId,
                                                  Long clientUserId, boolean allowSelfOwner) {
        OrganizationMember client = memberRepository.findByOrganizationIdAndUserId(orgId, clientUserId)
                .filter(m -> m.getMembershipStatus() != MembershipStatus.LEFT)
                .orElseThrow(() -> new ResourceNotFoundException("Cliente no encontrado en esta organización."));

        if (allowSelfOwner && staff.getRole() == OrganizationRole.OWNER
                && staff.getUser().getId().equals(clientUserId)) {
            return client;
        }
        if (client.getRole() != OrganizationRole.MEMBER) {
            throw new ForbiddenException("No puedes acceder al dossier ni modificar objetivos de personal o dirección.");
        }
        if (!client.getMembershipStatus().canCheckIn()) {
            throw new ForbiddenException("La membresía del socio no está activa para seguimiento de coaching.");
        }
        if (!staff.getRole().canManageBillingAndSettings()) {
            boolean isAssignedToMe = client.getAssignedCoach() != null
                    && client.getAssignedCoach().getId().equals(staff.getUser().getId());
            if (!isAssignedToMe) {
                throw new ForbiddenException("Solo dirección o el entrenador asignado pueden acceder a los datos de este cliente.");
            }
        }
        return client;
    }

    private static WorkoutSummaryDTO toWorkoutSummary(Workout w) {
        int exerciseCount = (int) w.getSets().stream().map(s -> s.getExercise().getId()).distinct().count();
        return WorkoutSummaryDTO.builder()
                .id(w.getId())
                .startedAt(w.getStartedAt())
                .finishedAt(w.getFinishedAt())
                .durationMinutes(w.getDurationMinutes())
                .totalVolume(w.getTotalVolume())
                .totalSets(w.getSets().size())
                .exerciseCount(exerciseCount)
                .routineId(w.getRoutine() != null ? w.getRoutine().getId() : null)
                .routineName(w.getRoutine() != null ? w.getRoutine().getName() : null)
                .build();
    }

    private static CoachingNoteDTO toNoteDTO(CoachingNote n) {
        return CoachingNoteDTO.builder()
                .id(n.getId())
                .organizationId(n.getOrganization().getId())
                .clientUserId(n.getClient().getId())
                .clientName(OrganizationAccessGuard.displayName(n.getClient()))
                .authorUserId(n.getAuthor().getId())
                .authorName(OrganizationAccessGuard.displayName(n.getAuthor()))
                .category(n.getCategory())
                .visibility(n.getVisibility())
                .content(n.getContent())
                .pinned(Boolean.TRUE.equals(n.getPinned()))
                .relatedWorkoutId(n.getRelatedWorkoutId())
                .createdAt(n.getCreatedAt())
                .updatedAt(n.getUpdatedAt())
                .build();
    }

    private static CoachingNudgeDTO toNudgeDTO(CoachingNudge n) {
        return CoachingNudgeDTO.builder()
                .id(n.getId())
                .organizationId(n.getOrganization().getId())
                .clientUserId(n.getClient().getId())
                .senderUserId(n.getSender().getId())
                .senderName(OrganizationAccessGuard.displayName(n.getSender()))
                .nudgeType(n.getNudgeType())
                .message(n.getMessage())
                .chatMessageId(n.getChatMessageId())
                .createdAt(n.getCreatedAt())
                .build();
    }

    private static LocalDateTime latestOf(LocalDateTime a, LocalDateTime b) {
        if (a == null) return b;
        if (b == null) return a;
        return a.isAfter(b) ? a : b;
    }
}
