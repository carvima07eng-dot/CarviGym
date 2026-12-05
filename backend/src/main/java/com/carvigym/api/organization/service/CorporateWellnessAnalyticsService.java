package com.carvigym.api.organization.service;

import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.gamification.dto.ChallengeDTO;
import com.carvigym.api.gamification.entity.Challenge;
import com.carvigym.api.gamification.entity.ChallengeParticipant;
import com.carvigym.api.gamification.repository.ChallengeParticipantRepository;
import com.carvigym.api.gamification.repository.ChallengeRepository;
import com.carvigym.api.gamification.service.ChallengeService;
import com.carvigym.api.organization.dto.*;
import com.carvigym.api.organization.entity.*;
import com.carvigym.api.organization.repository.GymCheckInRepository;
import com.carvigym.api.organization.repository.OrganizationMemberRepository;
import com.carvigym.api.organization.repository.OrganizationRepository;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.wellness.entity.DailyWellnessLog;
import com.carvigym.api.wellness.repository.DailyWellnessLogRepository;
import com.carvigym.api.wellness.service.WellnessService;
import com.carvigym.api.workout.repository.WorkoutRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Duration;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.*;

@Service
@RequiredArgsConstructor
public class CorporateWellnessAnalyticsService {

    public static final int K_ANONYMITY_MIN_USERS = 5;

    private final OrganizationAccessGuard accessGuard;
    private final OrganizationRepository organizationRepository;
    private final OrganizationMemberRepository memberRepository;
    private final GymCheckInRepository checkInRepository;
    private final WorkoutRepository workoutRepository;
    private final DailyWellnessLogRepository wellnessLogRepository;
    private final ChallengeRepository challengeRepository;
    private final ChallengeParticipantRepository participantRepository;
    private final ChallengeService challengeService;
    private final OrganizationAuditService auditService;

    @Transactional
    public OrganizationMemberDTO updateMyMembership(User user, Long orgId, UpdateMyMembershipRequest req) {
        OrganizationMember member = accessGuard.requireMember(orgId, user.getId());
        if (req.getDepartment() != null) {
            member.setDepartment(OrganizationAccessGuard.trimOrNull(req.getDepartment()));
        }
        if (req.getShareWellnessAggregate() != null
                && !req.getShareWellnessAggregate().equals(member.getShareWellnessAggregate())) {
            member.setShareWellnessAggregate(req.getShareWellnessAggregate());
            member.setWellnessConsentUpdatedAt(LocalDateTime.now());
        }
        if (req.getShareWellnessWithCoach() != null
                && !req.getShareWellnessWithCoach().equals(member.getShareWellnessWithCoach())) {
            member.setShareWellnessWithCoach(req.getShareWellnessWithCoach());
            member.setWellnessConsentUpdatedAt(LocalDateTime.now());
        }
        memberRepository.save(member);

        return OrganizationMemberDTO.builder()
                .userId(user.getId())
                .username(user.getUsername())
                .displayName(OrganizationAccessGuard.displayName(user))
                .profileImageUrl(user.getProfileImageUrl())
                .role(member.getRole())
                .membershipStatus(member.getMembershipStatus())
                .planName(member.getPlanName())
                .department(member.getDepartment())
                .renewalDate(member.getRenewalDate())
                .joinedAt(member.getJoinedAt())
                .shareWellnessAggregate(Boolean.TRUE.equals(member.getShareWellnessAggregate()))
                .shareWellnessWithCoach(Boolean.TRUE.equals(member.getShareWellnessWithCoach()))
                .parqClearanceStatus(member.getParqClearanceStatus())
                .ptCreditsRemaining(member.getPtCreditsRemaining())
                .build();
    }

    @Transactional(readOnly = true)
    public List<B2bDashboardDTO.DepartmentStatDTO> getDepartmentLeaderboard(User user, Long orgId) {
        accessGuard.requireActiveMember(orgId, user.getId());
        List<OrganizationMember> members = memberRepository.findByOrganizationIdOrderByJoinedAtAsc(orgId).stream()
                .filter(m -> m.getMembershipStatus().canCheckIn())
                .toList();
        if (members.isEmpty()) return List.of();

        LocalDateTime now = LocalDateTime.now();
        LocalDateTime thirtyDaysAgo = now.minusDays(30);
        List<Long> userIds = members.stream().map(m -> m.getUser().getId()).toList();

        Map<Long, Long> workouts30d = new HashMap<>();
        Map<Long, LocalDateTime> lastWorkout = new HashMap<>();
        for (Object[] row : workoutRepository.summarizeFinishedByUsersSince(userIds, thirtyDaysAgo)) {
            Long uid = ((Number) row[0]).longValue();
            workouts30d.put(uid, ((Number) row[1]).longValue());
            lastWorkout.put(uid, (LocalDateTime) row[3]);
        }
        Map<Long, Long> checkIns30d = new HashMap<>();
        Map<Long, LocalDateTime> lastCheckIn = new HashMap<>();
        for (Object[] row : checkInRepository.summarizeByUserSince(orgId, thirtyDaysAgo)) {
            Long uid = ((Number) row[0]).longValue();
            lastCheckIn.put(uid, (LocalDateTime) row[1]);
            checkIns30d.put(uid, ((Number) row[2]).longValue());
        }

        Map<String, List<OrganizationMember>> grouped = new LinkedHashMap<>();
        for (OrganizationMember m : members) {
            if (m.getDepartment() != null && !m.getDepartment().isBlank()) {
                grouped.computeIfAbsent(m.getDepartment().trim(), k -> new ArrayList<>()).add(m);
            }
        }

        return grouped.entrySet().stream().map(e -> {
            List<OrganizationMember> deptMembers = e.getValue();
            long active14d = 0;
            long totalWorkouts = 0;
            for (OrganizationMember m : deptMembers) {
                Long uid = m.getUser().getId();
                long w = workouts30d.getOrDefault(uid, 0L);
                long c = checkIns30d.getOrDefault(uid, 0L);
                totalWorkouts += w;
                LocalDateTime lastAct = latestOf(lastWorkout.get(uid), lastCheckIn.get(uid));
                if (lastAct != null && Duration.between(lastAct, now).toDays() <= 14 && (w > 0 || c > 0)) {
                    active14d++;
                }
            }
            double pct = deptMembers.isEmpty() ? 0.0
                    : OrganizationAccessGuard.round1((active14d * 100.0) / deptMembers.size());
            return B2bDashboardDTO.DepartmentStatDTO.builder()
                    .department(e.getKey())
                    .members(deptMembers.size())
                    .activeMembers(active14d)
                    .totalWorkouts30d(totalWorkouts)
                    .participationPct(pct)
                    .build();
        }).sorted(Comparator.comparing(B2bDashboardDTO.DepartmentStatDTO::getParticipationPct, Comparator.reverseOrder())
                .thenComparing(B2bDashboardDTO.DepartmentStatDTO::getTotalWorkouts30d, Comparator.reverseOrder())
                .thenComparing(B2bDashboardDTO.DepartmentStatDTO::getDepartment))
                .toList();
    }

    @Transactional(readOnly = true)
    public List<ChallengeDTO> listOrgChallenges(User user, Long orgId) {
        accessGuard.requireActiveMember(orgId, user.getId());
        return challengeService.getOrganizationChallenges(orgId, user.getId());
    }

    @Transactional
    public ChallengeDTO createOrgChallenge(User actor, Long orgId, CreateOrgChallengeRequest req) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.ORG_CHALLENGES);

        return challengeService.createOrganizationChallenge(
                org, actor,
                req.getTitle(), req.getDescription(),
                req.getTargetMetric(), req.getTeamMode(),
                req.getStartDate(), req.getEndDate(),
                req.getTargetValue(), req.getRewardXp(),
                !Boolean.FALSE.equals(req.getAutoEnrollActiveMembers())
        );
    }

    @Transactional(readOnly = true)
    public List<DepartmentChallengeStandingDTO> getChallengeDepartmentLeaderboard(User user, Long orgId, Long challengeId) {
        accessGuard.requireActiveMember(orgId, user.getId());
        challengeRepository.findByIdAndOrganizationId(challengeId, orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Reto de organización no encontrado"));

        List<ChallengeParticipant> participants = participantRepository
                .findByChallengeIdOrderByCurrentValueDesc(challengeId);
        Map<Long, String> deptByUser = new HashMap<>();
        for (OrganizationMember m : memberRepository.findByOrganizationIdOrderByJoinedAtAsc(orgId)) {
            if (!m.getMembershipStatus().canCheckIn()) continue;
            String dept = (m.getDepartment() != null && !m.getDepartment().isBlank())
                    ? m.getDepartment().trim() : "General";
            deptByUser.put(m.getUser().getId(), dept);
        }

        Map<String, List<Double>> scoresByDept = new LinkedHashMap<>();
        for (ChallengeParticipant cp : participants) {
            String dept = deptByUser.get(cp.getUser().getId());
            if (dept == null) continue;
            scoresByDept.computeIfAbsent(dept, k -> new ArrayList<>())
                    .add(cp.getCurrentValue() != null ? cp.getCurrentValue() : 0.0);
        }

        List<DepartmentChallengeStandingDTO> standings = new ArrayList<>();
        for (Map.Entry<String, List<Double>> e : scoresByDept.entrySet()) {
            // Suppress small departments (< 5 participants) to prevent individual activity attribution
            if (e.getValue().size() < K_ANONYMITY_MIN_USERS) {
                continue;
            }
            double total = e.getValue().stream().mapToDouble(Double::doubleValue).sum();
            double avg = e.getValue().isEmpty() ? 0.0 : total / e.getValue().size();
            standings.add(DepartmentChallengeStandingDTO.builder()
                    .department(e.getKey())
                    .participants(e.getValue().size())
                    .totalScore(OrganizationAccessGuard.round1(total))
                    .averageScorePerParticipant(OrganizationAccessGuard.round1(avg))
                    .build());
        }
        standings.sort(Comparator.comparing(DepartmentChallengeStandingDTO::getAverageScorePerParticipant, Comparator.reverseOrder())
                .thenComparing(DepartmentChallengeStandingDTO::getTotalScore, Comparator.reverseOrder())
                .thenComparing(DepartmentChallengeStandingDTO::getDepartment));
        for (int i = 0; i < standings.size(); i++) {
            standings.get(i).setPosition(i + 1);
        }
        return standings;
    }

    @Transactional(readOnly = true)
    public HrDashboardDTO getHrDashboard(User actor, Long orgId) {
        OrganizationMember admin = accessGuard.requireAdmin(orgId, actor.getId());
        Organization org = admin.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.HR_ANALYTICS);
        return buildHrDashboard(org);
    }

    @Transactional
    public HrDashboardDTO updateHrSettings(User actor, Long orgId, UpdateHrSettingsRequest req) {
        Organization org = organizationRepository.findByIdForUpdate(orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Organización no encontrada"));
        accessGuard.requireAdmin(orgId, actor.getId());
        accessGuard.requireFeature(org, OrganizationFeature.HR_ANALYTICS);

        if (req.getHrDailyAbsenteeismCostEur() != null) {
            org.setHrDailyAbsenteeismCostEur(req.getHrDailyAbsenteeismCostEur());
        }
        if (req.getHrBaselineAbsenteeismDays() != null) {
            org.setHrBaselineAbsenteeismDays(req.getHrBaselineAbsenteeismDays());
        }
        if (req.getDefaultDepartments() != null) {
            org.setDefaultDepartments(OrganizationAccessGuard.trimOrNull(req.getDefaultDepartments()));
        }
        if (req.getRequireJoinApproval() != null) {
            org.setRequireJoinApproval(req.getRequireJoinApproval());
        }
        if (req.getTagline() != null) {
            org.setTagline(OrganizationAccessGuard.trimOrNull(req.getTagline()));
        }
        if (req.getBillingEmail() != null) {
            org.setBillingEmail(OrganizationAccessGuard.trimOrNull(req.getBillingEmail()));
        }
        org.setUpdatedAt(LocalDateTime.now());
        organizationRepository.save(org);
        auditService.record(org, actor, "HR_SETTINGS_UPDATED", "ORGANIZATION", orgId,
                "Actualizada configuración de bienestar corporativo y ROI RRHH", Map.of());
        return buildHrDashboard(org);
    }

    @Transactional
    public HrDashboardDTO exportHrReportJson(User actor, Long orgId) {
        OrganizationMember admin = accessGuard.requireAdmin(orgId, actor.getId());
        Organization org = admin.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.HR_EXPORT);
        auditService.record(org, actor, "HR_REPORT_EXPORTED", "ORGANIZATION", orgId,
                "Exportado informe de bienestar RRHH (JSON)", Map.of("format", "json"));
        return buildHrDashboard(org);
    }

    @Transactional
    public String exportHrReportCsv(User actor, Long orgId) {
        OrganizationMember admin = accessGuard.requireAdmin(orgId, actor.getId());
        Organization org = admin.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.HR_EXPORT);

        HrDashboardDTO dash = buildHrDashboard(org);
        auditService.record(org, actor, "HR_REPORT_EXPORTED", "ORGANIZATION", orgId,
                "Exportado informe de bienestar RRHH (CSV)", Map.of("format", "csv"));
        StringBuilder csv = new StringBuilder("\uFEFF");
        csv.append("Seccion,Departamento,Empleados,Activos_14d,Participacion_Pct,Muestra_OptIn,Suprimido_K5,Motivo_Supresion,Sueno_Medio_h,Energia_Media,Estres_Medio,Readiness_Medio,Riesgo_Burnout_Pct,Entrenos_30d,Pasos_30d\n");

        csv.append(String.join(",",
                OrganizationAccessGuard.csvCell("RESUMEN_ORG"),
                OrganizationAccessGuard.csvCell(dash.getOrganizationName()),
                String.valueOf(dash.getTotalEmployees()),
                String.valueOf(dash.getActiveEmployees14d()),
                String.valueOf(dash.getActiveParticipationPct()),
                String.valueOf(dash.getOptedInWithWellbeingLogs30d()),
                String.valueOf(dash.isOrgWellbeingSuppressed()),
                OrganizationAccessGuard.csvCell(dash.getOrgSuppressionReason()),
                valOrSuppressed(dash.isOrgWellbeingSuppressed(), dash.getAvgSleepHours()),
                valOrSuppressed(dash.isOrgWellbeingSuppressed(), dash.getAvgEnergyLevel()),
                valOrSuppressed(dash.isOrgWellbeingSuppressed(), dash.getAvgStressLevel()),
                valOrSuppressed(dash.isOrgWellbeingSuppressed(), dash.getAvgReadinessScore()),
                valOrSuppressed(dash.isOrgWellbeingSuppressed(), dash.getBurnoutRiskPct()),
                "",
                String.valueOf(dash.getTotalSteps30d())
        )).append('\n');

        for (HrDashboardDTO.DepartmentWellbeingDTO d : dash.getDepartments()) {
            csv.append(String.join(",",
                    OrganizationAccessGuard.csvCell("DEPARTAMENTO"),
                    OrganizationAccessGuard.csvCell(d.getDepartment()),
                    String.valueOf(d.getTotalMembers()),
                    String.valueOf(d.getActiveMembers14d()),
                    String.valueOf(d.getParticipationPct()),
                    d.isSuppressed() ? "\"<5 / SUPRIMIDO\"" : String.valueOf(d.getWellbeingSampleSize()),
                    String.valueOf(d.isSuppressed()),
                    OrganizationAccessGuard.csvCell(d.getSuppressionReason()),
                    valOrSuppressed(d.isSuppressed(), d.getAvgSleepHours()),
                    valOrSuppressed(d.isSuppressed(), d.getAvgEnergyLevel()),
                    valOrSuppressed(d.isSuppressed(), d.getAvgStressLevel()),
                    valOrSuppressed(d.isSuppressed(), d.getAvgReadinessScore()),
                    valOrSuppressed(d.isSuppressed(), d.getBurnoutRiskPct()),
                    String.valueOf(d.getTotalWorkouts30d()),
                    String.valueOf(d.getTotalSteps30d())
            )).append('\n');
        }
        return csv.toString();
    }

    /**
     * Core HR Wellbeing Analytics engine:
     * - Strictly aggregates wellbeing ONLY over rows with wellbeingCheckInLogged == true (water/meal logs never trigger burnout!).
     * - Applies TRUE complementary k>=5 cell suppression to prevent difference attacks (e.g. 10 + 8 + 1).
     */
    private HrDashboardDTO buildHrDashboard(Organization org) {
        Long orgId = org.getId();
        LocalDateTime now = LocalDateTime.now();
        LocalDate today = LocalDate.now();
        LocalDate thirtyDaysAgoDate = today.minusDays(29);
        LocalDateTime thirtyDaysAgoDt = now.minusDays(30);

        List<OrganizationMember> members = memberRepository.findByOrganizationIdOrderByJoinedAtAsc(orgId);
        List<Long> allUserIds = members.stream().map(m -> m.getUser().getId()).toList();
        List<Long> optedInUserIds = members.stream()
                .filter(m -> Boolean.TRUE.equals(m.getShareWellnessAggregate()))
                .map(m -> m.getUser().getId())
                .toList();

        Map<Long, Long> workouts30d = new HashMap<>();
        Map<Long, LocalDateTime> lastWorkout = new HashMap<>();
        Map<Long, Long> checkIns30d = new HashMap<>();
        Map<Long, LocalDateTime> lastCheckIn = new HashMap<>();
        Map<Long, Long> optedInSteps30d = new HashMap<>();
        Set<Long> optedInSet = new HashSet<>(optedInUserIds);

        if (!allUserIds.isEmpty()) {
            for (Object[] row : workoutRepository.summarizeFinishedByUsersSince(allUserIds, thirtyDaysAgoDt)) {
                Long uid = ((Number) row[0]).longValue();
                workouts30d.put(uid, ((Number) row[1]).longValue());
                lastWorkout.put(uid, (LocalDateTime) row[3]);
            }
            for (Object[] row : checkInRepository.summarizeByUserSince(orgId, thirtyDaysAgoDt)) {
                Long uid = ((Number) row[0]).longValue();
                lastCheckIn.put(uid, (LocalDateTime) row[1]);
                checkIns30d.put(uid, ((Number) row[2]).longValue());
            }
        }
        // CRITICAL (C-1): Aggregate steps STRICTLY over opted-in users!
        if (!optedInUserIds.isEmpty()) {
            for (Object[] row : wellnessLogRepository.sumStepsByUsersBetween(optedInUserIds, thirtyDaysAgoDate, today)) {
                optedInSteps30d.put(((Number) row[0]).longValue(), ((Number) row[1]).longValue());
            }
        }

        // CRITICAL: strictly wellbeingCheckInLogged == true rows from opted-in users ONLY!
        Map<Long, List<DailyWellnessLog>> wellbeingLogsByUser = new HashMap<>();
        if (!optedInUserIds.isEmpty()) {
            for (DailyWellnessLog l : wellnessLogRepository
                    .findByUserIdInAndWellbeingCheckInLoggedTrueAndLogDateBetween(optedInUserIds, thirtyDaysAgoDate, today)) {
                wellbeingLogsByUser.computeIfAbsent(l.getUser().getId(), k -> new ArrayList<>()).add(l);
            }
        }

        long activeEmployees14d = 0;
        long totalOptedInStepsAll = 0;
        Map<String, List<OrganizationMember>> byDept = new LinkedHashMap<>();
        for (OrganizationMember m : members) {
            Long uid = m.getUser().getId();
            if (optedInSet.contains(uid)) {
                totalOptedInStepsAll += optedInSteps30d.getOrDefault(uid, 0L);
            }
            long w = workouts30d.getOrDefault(uid, 0L);
            long c = checkIns30d.getOrDefault(uid, 0L);
            LocalDateTime lastAct = latestOf(lastWorkout.get(uid), lastCheckIn.get(uid));
            if (lastAct != null && Duration.between(lastAct, now).toDays() <= 14 && (w > 0 || c > 0)) {
                activeEmployees14d++;
            }
            String dept = (m.getDepartment() != null && !m.getDepartment().isBlank())
                    ? m.getDepartment().trim() : "Sin departamento";
            byDept.computeIfAbsent(dept, k -> new ArrayList<>()).add(m);
        }

        WellbeingAggregate orgAgg = aggregateWellbeing(optedInUserIds, wellbeingLogsByUser);
        boolean orgSuppressed = orgAgg.userCount < K_ANONYMITY_MIN_USERS;
        boolean orgSleepSuppressed = orgSuppressed || orgAgg.sleepUserCount < K_ANONYMITY_MIN_USERS;
        String orgSuppressionReason = orgSuppressed
                ? "Se requieren al menos " + K_ANONYMITY_MIN_USERS + " empleados con consentimiento y check-ins de bienestar."
                : null;

        // Build raw department wellbeing rows (totalWorkouts30d & totalSteps30d strictly over opted-in members!)
        List<DeptWorkRow> deptRows = new ArrayList<>();
        for (Map.Entry<String, List<OrganizationMember>> e : byDept.entrySet()) {
            String dept = e.getKey();
            List<OrganizationMember> deptMembers = e.getValue();
            long deptActive = 0;
            long deptOptedInWorkouts = 0;
            long deptOptedInSteps = 0;
            List<Long> deptOptedIn = new ArrayList<>();
            for (OrganizationMember m : deptMembers) {
                Long uid = m.getUser().getId();
                long w = workouts30d.getOrDefault(uid, 0L);
                long c = checkIns30d.getOrDefault(uid, 0L);
                LocalDateTime lastAct = latestOf(lastWorkout.get(uid), lastCheckIn.get(uid));
                if (lastAct != null && Duration.between(lastAct, now).toDays() <= 14 && (w > 0 || c > 0)) {
                    deptActive++;
                }
                if (Boolean.TRUE.equals(m.getShareWellnessAggregate())) {
                    deptOptedIn.add(uid);
                    deptOptedInWorkouts += w;
                    deptOptedInSteps += optedInSteps30d.getOrDefault(uid, 0L);
                }
            }
            WellbeingAggregate deptAgg = aggregateWellbeing(deptOptedIn, wellbeingLogsByUser);
            boolean primarySuppressed = orgSuppressed || deptAgg.userCount < K_ANONYMITY_MIN_USERS;
            boolean sleepSuppressed = primarySuppressed || orgSleepSuppressed || deptAgg.sleepUserCount < K_ANONYMITY_MIN_USERS;
            String reason = primarySuppressed ? "PRIMARY_K_ANONYMITY" : null;
            deptRows.add(new DeptWorkRow(dept, deptMembers.size(), deptActive, deptOptedIn.size(),
                    deptAgg, deptOptedInWorkouts, deptOptedInSteps, primarySuppressed, sleepSuppressed, reason));
        }

        // TRUE COMPLEMENTARY SUPPRESSION:
        // Ensures the union of all suppressed departments contains >= 2 departments AND (if any wellbeing or opted-in
        // activity exists in the suppressed pool) >= K_ANONYMITY_MIN_USERS users, preventing both difference attacks
        // (10 + 8 + 1) and lone 0-count / single-opted-in-steps department isolation without over-suppressing healthy depts!
        if (!orgSuppressed) {
            long suppressedSampleSum = 0;
            long suppressedOptedInSum = 0;
            int suppressedTotalCount = 0;
            for (DeptWorkRow r : deptRows) {
                if (r.suppressed) {
                    suppressedTotalCount++;
                    suppressedSampleSum += r.agg.userCount;
                    suppressedOptedInSum += r.optedInCount;
                }
            }
            while (suppressedTotalCount > 0 && (
                    suppressedTotalCount < 2
                    || (suppressedSampleSum > 0 && suppressedSampleSum < K_ANONYMITY_MIN_USERS)
                    || (suppressedOptedInSum > 0 && suppressedOptedInSum < K_ANONYMITY_MIN_USERS))) {
                DeptWorkRow smallestUnsuppressed = deptRows.stream()
                        .filter(r -> !r.suppressed)
                        .min(Comparator.comparingLong((DeptWorkRow r) -> r.agg.userCount)
                                .thenComparingLong(r -> r.optedInCount)
                                .thenComparing(r -> r.department))
                        .orElse(null);
                if (smallestUnsuppressed == null) break;
                smallestUnsuppressed.suppressed = true;
                smallestUnsuppressed.sleepSuppressed = true;
                smallestUnsuppressed.suppressionReason = "COMPLEMENTARY_K_ANONYMITY";
                suppressedSampleSum += smallestUnsuppressed.agg.userCount;
                suppressedOptedInSum += smallestUnsuppressed.optedInCount;
                suppressedTotalCount++;
            }
        }

        // Per-metric complementary k>=5 suppression for avgSleepHours (prevents isolating a single sleep reporter!)
        if (!orgSleepSuppressed) {
            long suppressedSleepSum = 0;
            int suppressedSleepWithDataCount = 0;
            for (DeptWorkRow r : deptRows) {
                if (r.sleepSuppressed && r.agg.sleepUserCount > 0) {
                    suppressedSleepSum += r.agg.sleepUserCount;
                    suppressedSleepWithDataCount++;
                }
            }
            while (suppressedSleepWithDataCount > 0
                    && (suppressedSleepWithDataCount < 2 || suppressedSleepSum < K_ANONYMITY_MIN_USERS)) {
                DeptWorkRow smallestVisibleSleep = deptRows.stream()
                        .filter(r -> !r.sleepSuppressed)
                        .min(Comparator.comparingLong((DeptWorkRow r) -> r.agg.sleepUserCount)
                                .thenComparing(r -> r.department))
                        .orElse(null);
                if (smallestVisibleSleep == null) break;
                smallestVisibleSleep.sleepSuppressed = true;
                suppressedSleepSum += smallestVisibleSleep.agg.sleepUserCount;
                suppressedSleepWithDataCount++;
            }
        }

        List<HrDashboardDTO.DepartmentWellbeingDTO> deptDtos = deptRows.stream().map(r -> {
            double partPct = r.totalMembers == 0 ? 0.0
                    : OrganizationAccessGuard.round1((r.activeMembers14d * 100.0) / r.totalMembers);
            return HrDashboardDTO.DepartmentWellbeingDTO.builder()
                    .department(r.department)
                    .totalMembers(r.totalMembers)
                    .activeMembers14d(r.activeMembers14d)
                    .participationPct(partPct)
                    // Mask optedInCount, workouts & steps on suppressed departments so k<5 individual activity never leaks!
                    .optedInCount(r.suppressed ? 0L : r.optedInCount)
                    .wellbeingSampleSize(r.suppressed ? 0L : r.agg.userCount)
                    .suppressed(r.suppressed)
                    .suppressionReason(r.suppressionReason)
                    .avgSleepHours(r.sleepSuppressed ? null : r.agg.avgSleep)
                    .avgEnergyLevel(r.suppressed ? null : r.agg.avgEnergy)
                    .avgStressLevel(r.suppressed ? null : r.agg.avgStress)
                    .avgReadinessScore(r.suppressed ? null : r.agg.avgReadiness)
                    .burnoutRiskPct(r.suppressed ? null : r.agg.burnoutPct)
                    .totalWorkouts30d(r.suppressed ? 0L : r.totalWorkouts30d)
                    .totalSteps30d(r.suppressed ? 0L : r.totalSteps30d)
                    .build();
        }).sorted(Comparator.comparing(HrDashboardDTO.DepartmentWellbeingDTO::getParticipationPct, Comparator.reverseOrder())
                .thenComparing(HrDashboardDTO.DepartmentWellbeingDTO::getDepartment))
                .toList();

        long totalEmployees = members.size();
        double activeParticipationPct = totalEmployees == 0 ? 0.0
                : OrganizationAccessGuard.round1((activeEmployees14d * 100.0) / totalEmployees);
        double optInRatePct = totalEmployees == 0 ? 0.0
                : OrganizationAccessGuard.round1((optedInUserIds.size() * 100.0) / totalEmployees);
        long safeOrgSteps30d = orgSuppressed ? 0L : totalOptedInStepsAll;
        double avgDailySteps = (orgSuppressed || optedInUserIds.isEmpty()) ? 0.0
                : OrganizationAccessGuard.round1(safeOrgSteps30d / (optedInUserIds.size() * 30.0));

        HrDashboardDTO.HrRoiDTO roi = computeHrRoi(org, totalEmployees, activeParticipationPct);

        return HrDashboardDTO.builder()
                .organizationId(orgId)
                .organizationName(org.getName())
                .kAnonymityThreshold(K_ANONYMITY_MIN_USERS)
                .totalEmployees(totalEmployees)
                .activeEmployees14d(activeEmployees14d)
                .activeParticipationPct(activeParticipationPct)
                .optedInEmployees(optedInUserIds.size())
                .optInRatePct(optInRatePct)
                .optedInWithWellbeingLogs30d(orgAgg.userCount)
                .orgWellbeingSuppressed(orgSuppressed)
                .orgSuppressionReason(orgSuppressionReason)
                .avgSleepHours(orgSleepSuppressed ? null : orgAgg.avgSleep)
                .avgEnergyLevel(orgSuppressed ? null : orgAgg.avgEnergy)
                .avgStressLevel(orgSuppressed ? null : orgAgg.avgStress)
                .avgReadinessScore(orgSuppressed ? null : orgAgg.avgReadiness)
                .burnoutRiskPct(orgSuppressed ? null : orgAgg.burnoutPct)
                .totalSteps30d(safeOrgSteps30d)
                .avgDailySteps(avgDailySteps)
                .departments(deptDtos)
                .roi(roi)
                .generatedAt(now)
                .build();
    }

    private static HrDashboardDTO.HrRoiDTO computeHrRoi(Organization org, long coveredEmployees, double activeParticipationPct) {
        double dailyCost = org.getHrDailyAbsenteeismCostEur() != null ? org.getHrDailyAbsenteeismCostEur() : 180.0;
        double baselineDays = org.getHrBaselineAbsenteeismDays() != null ? org.getHrBaselineAbsenteeismDays() : 9.5;
        double reductionPct = Math.min(22.0, OrganizationAccessGuard.round1(activeParticipationPct * 0.25));
        double daysSaved = OrganizationAccessGuard.round1(coveredEmployees * baselineDays * (reductionPct / 100.0));
        double annualSavings = OrganizationAccessGuard.round1(daysSaved * dailyCost);

        SubscriptionTier tier = org.getSubscriptionTier() != null ? org.getSubscriptionTier() : SubscriptionTier.PRO;
        double annualPlatformCost = "ANNUAL".equalsIgnoreCase(org.getBillingCycle())
                ? tier.getAnnualSaaSPriceEur()
                : tier.getMonthlySaaSPriceEur() * 12.0;
        double netValue = OrganizationAccessGuard.round1(annualSavings - annualPlatformCost);
        double roiMultiple = annualPlatformCost > 0
                ? Math.round((annualSavings / annualPlatformCost) * 100.0) / 100.0
                : 0.0;

        String methodology = String.format(Locale.US,
                "Modelo conservador: %d empleados × %.1f días/año de absentismo base × %.1f%% reducción estimada "
                        + "(25%% de la participación activa %.1f%%, tope 22%%) × %.0f €/día frente a %.0f €/año de licencia %s.",
                coveredEmployees, baselineDays, reductionPct, activeParticipationPct, dailyCost, annualPlatformCost, tier.name());

        return HrDashboardDTO.HrRoiDTO.builder()
                .coveredEmployees(coveredEmployees)
                .dailyAbsenteeismCostEur(dailyCost)
                .baselineAbsenteeismDaysPerEmployee(baselineDays)
                .estimatedAbsenteeismReductionPct(reductionPct)
                .estimatedDaysSavedPerYear(daysSaved)
                .estimatedAnnualSavingsEur(annualSavings)
                .annualPlatformCostEur(annualPlatformCost)
                .netAnnualValueEur(netValue)
                .roiMultiple(roiMultiple)
                .methodologyNote(methodology)
                .build();
    }

    private record WellbeingAggregate(long userCount, long sleepUserCount, Double avgSleep, Double avgEnergy,
                                      Double avgStress, Double avgReadiness, Double burnoutPct) {}

    private static final class DeptWorkRow {
        final String department;
        final long totalMembers;
        final long activeMembers14d;
        final long optedInCount;
        final WellbeingAggregate agg;
        final long totalWorkouts30d;
        final long totalSteps30d;
        boolean suppressed;
        boolean sleepSuppressed;
        String suppressionReason;

        DeptWorkRow(String department, long totalMembers, long activeMembers14d, long optedInCount,
                    WellbeingAggregate agg, long totalWorkouts30d, long totalSteps30d,
                    boolean suppressed, boolean sleepSuppressed, String suppressionReason) {
            this.department = department;
            this.totalMembers = totalMembers;
            this.activeMembers14d = activeMembers14d;
            this.optedInCount = optedInCount;
            this.agg = agg;
            this.totalWorkouts30d = totalWorkouts30d;
            this.totalSteps30d = totalSteps30d;
            this.suppressed = suppressed;
            this.sleepSuppressed = sleepSuppressed;
            this.suppressionReason = suppressionReason;
        }
    }

    /**
     * Aggregates per-user means first (equal weight per employee regardless of check-in frequency)
     * strictly across wellbeingCheckInLogged == true rows.
     */
    private static WellbeingAggregate aggregateWellbeing(List<Long> optedInUserIds,
                                                         Map<Long, List<DailyWellnessLog>> logsByUser) {
        double sleepSum = 0;
        int sleepUsers = 0;
        double energySum = 0;
        double stressSum = 0;
        double readinessSum = 0;
        int burnoutUsers = 0;
        int totalUsersWithLogs = 0;

        for (Long uid : optedInUserIds) {
            List<DailyWellnessLog> userLogs = logsByUser.get(uid);
            if (userLogs == null || userLogs.isEmpty()) continue;
            totalUsersWithLogs++;

            double uSleepSum = 0;
            int uSleepCount = 0;
            double uEnergySum = 0;
            double uStressSum = 0;
            double uReadinessSum = 0;
            int uBurnoutDays = 0;

            for (DailyWellnessLog l : userLogs) {
                if (l.getSleepHours() != null && l.getSleepHours() > 0) {
                    uSleepSum += l.getSleepHours();
                    uSleepCount++;
                }
                int energy = l.getEnergyLevel() != null ? l.getEnergyLevel() : 3;
                int stress = l.getStressLevel() != null ? l.getStressLevel() : 2;
                uEnergySum += energy;
                uStressSum += stress;
                uReadinessSum += WellnessService.computeReadinessScore(l);

                boolean highRiskDay = stress >= 4
                        || (l.getSleepHours() != null && l.getSleepHours() > 0 && l.getSleepHours() < 6.0)
                        || energy <= 2;
                if (highRiskDay) uBurnoutDays++;
            }

            if (uSleepCount > 0) {
                sleepSum += (uSleepSum / uSleepCount);
                sleepUsers++;
            }
            energySum += (uEnergySum / userLogs.size());
            stressSum += (uStressSum / userLogs.size());
            readinessSum += (uReadinessSum / userLogs.size());
            if ((double) uBurnoutDays / userLogs.size() >= 0.4) {
                burnoutUsers++;
            }
        }

        if (totalUsersWithLogs == 0) {
            return new WellbeingAggregate(0, 0, null, null, null, null, null);
        }
        return new WellbeingAggregate(
                totalUsersWithLogs,
                sleepUsers,
                sleepUsers >= K_ANONYMITY_MIN_USERS ? OrganizationAccessGuard.round1(sleepSum / sleepUsers) : null,
                OrganizationAccessGuard.round1(energySum / totalUsersWithLogs),
                OrganizationAccessGuard.round1(stressSum / totalUsersWithLogs),
                OrganizationAccessGuard.round1(readinessSum / totalUsersWithLogs),
                OrganizationAccessGuard.round1((burnoutUsers * 100.0) / totalUsersWithLogs)
        );
    }

    private static String valOrSuppressed(boolean suppressed, Double value) {
        if (suppressed) return "\"SUPRIMIDO\"";
        return value != null ? String.valueOf(value) : "";
    }

    private static LocalDateTime latestOf(LocalDateTime a, LocalDateTime b) {
        if (a == null) return b;
        if (b == null) return a;
        return a.isAfter(b) ? a : b;
    }
}
