package com.carvigym.api.organization.service;

import com.carvigym.api.boss.service.BossFightService;
import com.carvigym.api.chat.service.ChatService;
import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.gamification.dto.StreakDTO;
import com.carvigym.api.gamification.repository.ChallengeParticipantRepository;
import com.carvigym.api.gamification.repository.ChallengeRepository;
import com.carvigym.api.gamification.service.ChallengeService;
import com.carvigym.api.gamification.service.StreakService;
import com.carvigym.api.organization.dto.*;
import com.carvigym.api.organization.entity.*;
import com.carvigym.api.organization.repository.*;
import com.carvigym.api.program.repository.TrainingProgramRepository;
import com.carvigym.api.routine.dto.RoutineDTO;
import com.carvigym.api.routine.entity.Routine;
import com.carvigym.api.routine.entity.RoutineExercise;
import com.carvigym.api.routine.repository.RoutineRepository;
import com.carvigym.api.routine.service.RoutineService;
import com.carvigym.api.upload.service.FileStorageService;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.workout.repository.WorkoutRepository;
import com.carvigym.api.workout.repository.WorkoutSetRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.web.multipart.MultipartFile;

import java.security.SecureRandom;
import java.text.Normalizer;
import java.time.DayOfWeek;
import java.time.Duration;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.LocalTime;
import java.time.temporal.TemporalAdjusters;
import java.util.*;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class OrganizationService {

    private static final String CODE_CHARS = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
    private static final SecureRandom RANDOM = new SecureRandom();
    private static final int OCCUPANCY_WINDOW_MINUTES = 90;
    private static final int ANTI_PASSBACK_MINUTES = 5;
    private static final int MAX_SELF_CHECKINS_PER_DAY = 2;
    private static final int MAX_DEMO_SANDBOXES_PER_USER = 2;
    private static final int TRIAL_DURATION_DAYS = 14;
    private static final LocalDate SUSPENDED_SENTINEL_DATE = LocalDate.of(1970, 1, 1);
    private static final Set<String> ALLOWED_STAFF_CHECKIN_METHODS = Set.of("QR", "MANUAL", "KIOSK", "NFC");
    private static final int MAX_RECURRING_CLASSES_PER_BATCH = 40;
    private static final List<BookingStatus> OCCUPIED_BOOKING_STATUSES = List.of(
            BookingStatus.CONFIRMED, BookingStatus.ATTENDED, BookingStatus.NO_SHOW);

    private final OrganizationAccessGuard accessGuard;
    private final OrganizationRepository organizationRepository;
    private final OrganizationMemberRepository memberRepository;
    private final GymCheckInRepository checkInRepository;
    private final GymClassRepository classRepository;
    private final GymClassBookingRepository bookingRepository;
    private final ClubAnnouncementRepository announcementRepository;
    private final ClubAnnouncementReadRepository announcementReadRepository;
    private final ClubWaiverTemplateRepository waiverTemplateRepository;
    private final MemberWaiverAcceptanceRepository waiverAcceptanceRepository;
    private final PtSessionPackRepository ptSessionPackRepository;
    private final PtCreditTransactionRepository ptCreditTransactionRepository;
    private final RetentionPlaybookRepository retentionPlaybookRepository;
    private final RetentionInterventionRepository retentionInterventionRepository;
    private final OrganizationAuditLogRepository auditLogRepository;
    private final CoachingNoteRepository coachingNoteRepository;
    private final CoachingNudgeRepository coachingNudgeRepository;
    private final OrganizationQuoteRequestRepository quoteRequestRepository;
    private final TrainingProgramRepository trainingProgramRepository;
    private final ChallengeRepository challengeRepository;
    private final ChallengeParticipantRepository challengeParticipantRepository;
    private final ChallengeService challengeService;
    private final WorkoutRepository workoutRepository;
    private final WorkoutSetRepository workoutSetRepository;
    private final RoutineRepository routineRepository;
    private final ChatService chatService;
    private final StreakService streakService;
    private final BossFightService bossFightService;
    private final CoachingCrmService coachingCrmService;
    private final OrganizationWaiverService waiverService;
    private final OrganizationAuditService auditService;
    private final ClubAnnouncementService announcementService;
    private final DemoSandboxSeeder demoSandboxSeeder;
    private final FileStorageService fileStorageService;
    private final SimpMessagingTemplate messagingTemplate;
    private final PlatformTransactionManager transactionManager;

    @Value("${carvigym.billing.self-serve-tier-switching:true}")
    private boolean selfServeTierSwitching;

    // ------------------------------------------------------------------ Organization Creation & Sandbox

    public OrganizationSummaryDTO createOrganization(User owner, CreateOrganizationRequest req) {
        DataIntegrityViolationException lastConflict = null;
        for (int attempt = 0; attempt < 4; attempt++) {
            final boolean forceSuffix = attempt > 0;
            try {
                TransactionTemplate tx = new TransactionTemplate(transactionManager);
                tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
                return tx.execute(status -> createOrganizationInternal(owner, req, false, null, forceSuffix));
            } catch (DataIntegrityViolationException ex) {
                lastConflict = ex;
            }
        }
        throw lastConflict;
    }

    @Transactional
    public OrganizationSummaryDTO createDemoSandbox(User user, OrganizationType type) {
        if (organizationRepository.countByOwnerIdAndIsDemoTrue(user.getId()) >= MAX_DEMO_SANDBOXES_PER_USER) {
            throw new BadRequestException("Puedes tener un máximo de " + MAX_DEMO_SANDBOXES_PER_USER
                    + " entornos demo activos simultáneamente. Elimina uno antes de crear otro.");
        }
        OrganizationType effectiveType = type != null ? type : OrganizationType.GYM;
        CreateOrganizationRequest req = new CreateOrganizationRequest();
        req.setOrgType(effectiveType);
        req.setIsPublicDirectory(false);
        req.setSeedStarterContent(false);

        switch (effectiveType) {
            case CORPORATE -> {
                req.setName("CarviCorp Wellness Hub");
                req.setTagline("Bienestar corporativo con analítica RRHH anonimizada");
                req.setCity("Madrid");
                req.setAddress("Paseo de la Castellana 200");
                req.setDescription("Programa integral de bienestar corporativo: retos por departamentos, clases activas y Spotter IA ergonómico.");
                req.setBrandColor("#00B4D8");
                req.setSecondaryColor("#22D39B");
                req.setSubscriptionTier(SubscriptionTier.ENTERPRISE);
                req.setMaxCapacity(120);
                req.setMonthlyFeeEur(19.0);
                req.setDefaultDepartments("Ingeniería,Producto,Ventas,Operaciones");
            }
            case STUDIO -> {
                req.setName("CarviStudio Boutique PT");
                req.setTagline("Entrenamiento personal & small groups con VBT");
                req.setCity("Barcelona");
                req.setAddress("C/ Enric Granados 48");
                req.setDescription("Estudio boutique de entrenamiento personal 1-a-1 con CRM de clientes, dossiers biomecánicos y rutinas a medida.");
                req.setBrandColor("#FF5C8A");
                req.setSecondaryColor("#FFB703");
                req.setSubscriptionTier(SubscriptionTier.PRO);
                req.setMaxCapacity(28);
                req.setMonthlyFeeEur(89.0);
            }
            case CHAIN -> {
                req.setName("CarviChain Fitness Group");
                req.setTagline("Operación multi-sede con estándares unificados");
                req.setCity("Madrid");
                req.setAddress("Av. de Europa 15");
                req.setSiteLabel("Sede Central");
                req.setDescription("Cadena de clubes inteligentes con control multi-sede, wallboards en vivo y CRM de entrenadores.");
                req.setBrandColor("#6366F1");
                req.setSecondaryColor("#14B8A6");
                req.setSubscriptionTier(SubscriptionTier.ENTERPRISE);
                req.setMaxCapacity(160);
                req.setMonthlyFeeEur(54.0);
            }
            default -> {
                req.setName("CarviGym Performance Club");
                req.setTagline("Gimnasio inteligente · QR, Clases & Spotter IA");
                req.setCity("Madrid");
                req.setAddress("Av. del Deporte 42");
                req.setDescription("Gimnasio inteligente con acceso QR, clases en directo, seguimiento de entrenadores y Spotter IA verificado.");
                req.setBrandColor("#7C5CFF");
                req.setSecondaryColor("#00D9FF");
                req.setSubscriptionTier(SubscriptionTier.PRO);
                req.setMaxCapacity(90);
                req.setMonthlyFeeEur(54.0);
            }
        }

        OrganizationSummaryDTO summary = createOrganizationInternal(user, req, true, null, true);
        Organization org = organizationRepository.findById(summary.getId()).orElseThrow();
        demoSandboxSeeder.populateDemoOrganization(org, user, LocalDateTime.now());

        long members = memberRepository.countByOrganizationId(org.getId());
        long occ = checkInRepository.countActiveOccupancy(org.getId(), LocalDateTime.now().minusMinutes(OCCUPANCY_WINDOW_MINUTES));
        OrganizationMember ownerMember = memberRepository.findByOrganizationIdAndUserId(org.getId(), user.getId()).orElseThrow();
        return toSummaryDTO(org, ownerMember, members, occ);
    }

    private OrganizationSummaryDTO createOrganizationInternal(User owner, CreateOrganizationRequest req,
                                                              boolean isDemo, Organization parentOrg,
                                                              boolean forceRandomSuffix) {
        OrganizationType type = req.getOrgType() != null ? req.getOrgType() : OrganizationType.GYM;
        SubscriptionTier tier;
        if (!selfServeTierSwitching && !isDemo && parentOrg == null) {
            if (req.getSubscriptionTier() != null && req.getSubscriptionTier() != SubscriptionTier.STARTER) {
                throw new BadRequestException(
                        "El alta directa en planes de pago requiere presupuesto comercial. Inicia en STARTER o solicita presupuesto en /api/organizations/quotes.");
            }
            tier = SubscriptionTier.STARTER;
        } else {
            tier = req.getSubscriptionTier() != null ? req.getSubscriptionTier() : SubscriptionTier.PRO;
        }
        LocalDateTime now = LocalDateTime.now();
        String slug = uniqueSlug(req.getName(), forceRandomSuffix);
        String inviteCode = uniqueInviteCode(type.getInvitePrefix());

        String requestedTagline = OrganizationAccessGuard.trimOrNull(req.getTagline());
        String requestedBrand = req.getBrandColor();
        String requestedSecondary = req.getSecondaryColor();
        if (!isDemo && parentOrg == null && !tier.includes(OrganizationFeature.CUSTOM_BRANDING)) {
            boolean customBrand = requestedBrand != null && !requestedBrand.equalsIgnoreCase(type.getDefaultBrandColor());
            boolean customSecondary = requestedSecondary != null && !requestedSecondary.equalsIgnoreCase(type.getDefaultSecondaryColor());
            if (customBrand || customSecondary || requestedTagline != null) {
                throw new com.carvigym.api.common.exception.PlanUpgradeRequiredException(OrganizationFeature.CUSTOM_BRANDING);
            }
        }

        Organization org = Organization.builder()
                .name(req.getName().trim())
                .slug(slug)
                .orgType(type)
                .inviteCode(inviteCode)
                .tagline(requestedTagline)
                .description(OrganizationAccessGuard.trimOrNull(req.getDescription()))
                .city(OrganizationAccessGuard.trimOrNull(req.getCity()))
                .address(OrganizationAccessGuard.trimOrNull(req.getAddress()))
                .siteLabel(OrganizationAccessGuard.trimOrNull(req.getSiteLabel()))
                .parentOrganization(parentOrg)
                .brandColor(requestedBrand != null ? requestedBrand : type.getDefaultBrandColor())
                .secondaryColor(requestedSecondary != null ? requestedSecondary : type.getDefaultSecondaryColor())
                .subscriptionTier(tier)
                .billingCycle(req.getBillingCycle() != null ? req.getBillingCycle().toUpperCase(Locale.ROOT) : "MONTHLY")
                .billingEmail(OrganizationAccessGuard.trimOrNull(req.getBillingEmail()))
                .defaultDepartments(OrganizationAccessGuard.trimOrNull(req.getDefaultDepartments()))
                .maxMembers(tier.getMaxMembers())
                .maxCapacity(req.getMaxCapacity() != null ? req.getMaxCapacity() : type.getDefaultMaxCapacity())
                .monthlyFeeEur(req.getMonthlyFeeEur() != null ? req.getMonthlyFeeEur() : type.getDefaultMonthlyFeeEur())
                .isPublicDirectory(!isDemo && (req.getIsPublicDirectory() != null
                        ? req.getIsPublicDirectory()
                        : type.isDefaultPublicDirectory()))
                .requireJoinApproval(Boolean.TRUE.equals(req.getRequireJoinApproval()))
                .isDemo(isDemo)
                .owner(owner)
                .createdAt(now)
                .updatedAt(now)
                .build();
        org = organizationRepository.saveAndFlush(org);

        OrganizationMember ownerMember = OrganizationMember.builder()
                .organization(org)
                .user(owner)
                .role(OrganizationRole.OWNER)
                .membershipStatus(MembershipStatus.ACTIVE)
                .planName(type.getOwnerPlanName())
                .monthlyPriceEur(0.0)
                .department(type == OrganizationType.CORPORATE ? "Dirección" : null)
                .passToken(generateToken(16))
                .renewalDate(LocalDate.now().plusMonths(1))
                .joinedAt(now)
                .coachingCapacity(30)
                .build();
        ownerMember = memberRepository.save(ownerMember);

        if (!isDemo) {
            seedWelcomeAnnouncement(org, owner, now);
            if (Boolean.TRUE.equals(req.getSeedStarterContent())) {
                seedOptInStarterClasses(org, owner, now);
            }
        }
        return toSummaryDTO(org, ownerMember, 1L, 0L);
    }

    // ------------------------------------------------------------------ Listing & Discovery (Batch, No N+1)

    @Transactional(readOnly = true)
    public List<OrganizationSummaryDTO> listMyOrganizations(User user) {
        List<OrganizationMember> memberships = memberRepository.findActiveByUserIdOrderByJoinedAtDesc(user.getId());
        if (memberships.isEmpty()) return List.of();
        List<Long> orgIds = memberships.stream().map(m -> m.getOrganization().getId()).distinct().toList();
        Map<Long, Long> memberCounts = batchMemberCounts(orgIds);
        Map<Long, Long> occCounts = batchOccupancyCounts(orgIds);

        return memberships.stream().map(m -> {
            Organization org = m.getOrganization();
            return toSummaryDTO(org, m,
                    memberCounts.getOrDefault(org.getId(), 0L),
                    occCounts.getOrDefault(org.getId(), 0L));
        }).toList();
    }

    @Transactional(readOnly = true)
    public List<OrganizationSummaryDTO> listPublicDirectory(User user) {
        List<Organization> orgs = organizationRepository.findTop20ByIsPublicDirectoryTrueAndIsDemoFalseOrderByCreatedAtDesc();
        if (orgs.isEmpty()) return List.of();
        Map<Long, OrganizationMember> myMemberships = memberRepository.findActiveByUserIdOrderByJoinedAtDesc(user.getId())
                .stream().collect(Collectors.toMap(m -> m.getOrganization().getId(), m -> m, (a, b) -> a));
        List<Long> orgIds = orgs.stream().map(Organization::getId).toList();
        Map<Long, Long> memberCounts = batchMemberCounts(orgIds);
        Map<Long, Long> occCounts = batchOccupancyCounts(orgIds);

        return orgs.stream()
                .map(org -> toSummaryDTO(org, myMemberships.get(org.getId()),
                        memberCounts.getOrDefault(org.getId(), 0L),
                        occCounts.getOrDefault(org.getId(), 0L)))
                .toList();
    }

    // ------------------------------------------------------------------ Joining (Pessimistic Lock + Anti-Bypass)

    @Transactional
    public OrganizationSummaryDTO joinByInviteCode(User user, JoinOrganizationRequest req) {
        String code = req.getInviteCode().trim().toUpperCase(Locale.ROOT);
        Organization found = organizationRepository.findByInviteCodeIgnoreCase(code)
                .orElseThrow(() -> new ResourceNotFoundException("Código de club o empresa no encontrado"));
        if (Boolean.TRUE.equals(found.getIsDemo())) {
            throw new ForbiddenException("No es posible unirse a un entorno demo mediante código de invitación.");
        }
        return joinOrganizationLocked(user, found.getId(), req.getDepartment());
    }

    @Transactional
    public OrganizationSummaryDTO joinPublicOrganization(User user, Long orgId, JoinPublicOrganizationRequest req) {
        Organization org = organizationRepository.findByIdForUpdate(orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Organización no encontrada"));
        if (!Boolean.TRUE.equals(org.getIsPublicDirectory()) || Boolean.TRUE.equals(org.getIsDemo())) {
            throw new ForbiddenException("Esta organización es privada y requiere un código de invitación.");
        }
        return joinOrganizationInternal(user, org, req != null ? req.getDepartment() : null);
    }

    private OrganizationSummaryDTO joinOrganizationLocked(User user, Long orgId, String department) {
        Organization org = organizationRepository.findByIdForUpdate(orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Organización no encontrada"));
        return joinOrganizationInternal(user, org, department);
    }

    private OrganizationSummaryDTO joinOrganizationInternal(User user, Organization org, String department) {
        Long orgId = org.getId();
        Optional<OrganizationMember> existingOpt = memberRepository.findByOrganizationIdAndUserId(orgId, user.getId());
        if (existingOpt.isPresent()) {
            OrganizationMember existing = existingOpt.get();
            if (existing.getMembershipStatus() == MembershipStatus.LEFT) {
                // Block /leave + /join suspension or admin-removal bypass!
                if (SUSPENDED_SENTINEL_DATE.equals(existing.getRenewalDate())) {
                    throw new ForbiddenException(
                            "Tu membresía anterior fue suspendida, vencida o dada de baja. Contacta con la dirección del club para reactivarla.");
                }
                checkSeatCapForNewMember(org);
                LocalDate today = LocalDate.now();
                LocalDate priorRenewal = existing.getRenewalDate();
                boolean hadExpiredTerm = priorRenewal != null && priorRenewal.isBefore(today);
                boolean wasTrialPlan = existing.getPlanName() != null
                        && existing.getPlanName().toLowerCase(Locale.ROOT).contains("prueba");

                // H-2: NEVER extend renewalDate beyond existing expiry, NEVER upgrade TRIAL -> ACTIVE, NEVER overwrite original joinedAt!
                MembershipStatus nextStatus;
                if (Boolean.TRUE.equals(org.getRequireJoinApproval())) {
                    nextStatus = MembershipStatus.PENDING;
                } else if (hadExpiredTerm) {
                    nextStatus = MembershipStatus.EXPIRED;
                } else if (wasTrialPlan) {
                    nextStatus = MembershipStatus.TRIAL;
                } else {
                    nextStatus = MembershipStatus.ACTIVE;
                }
                existing.setMembershipStatus(nextStatus);
                existing.setRole(OrganizationRole.MEMBER);
                existing.setDepartment(OrganizationAccessGuard.trimOrNull(department));
                existing.setPassToken(generateToken(16));
                if (priorRenewal == null) {
                    existing.setRenewalDate(today);
                }
                existing = memberRepository.save(existing);
            }
            // Existing EXPIRED / PAUSED / PENDING / ACTIVE / TRIAL members are returned WITHOUT self-reactivating!
            long members = memberRepository.countByOrganizationId(orgId);
            long occ = checkInRepository.countActiveOccupancy(orgId, LocalDateTime.now().minusMinutes(OCCUPANCY_WINDOW_MINUTES));
            return toSummaryDTO(org, existing, members, occ);
        }

        checkSeatCapForNewMember(org);

        MembershipStatus initialStatus = Boolean.TRUE.equals(org.getRequireJoinApproval())
                ? MembershipStatus.PENDING : MembershipStatus.ACTIVE;
        OrganizationMember member = OrganizationMember.builder()
                .organization(org)
                .user(user)
                .role(OrganizationRole.MEMBER)
                .membershipStatus(initialStatus)
                .planName(org.getOrgType().getMemberPlanName())
                .monthlyPriceEur(org.getMonthlyFeeEur())
                .department(OrganizationAccessGuard.trimOrNull(department))
                .passToken(generateToken(16))
                .renewalDate(LocalDate.now().plusMonths(1))
                .joinedAt(LocalDateTime.now())
                .build();
        member = memberRepository.save(member);

        long members = memberRepository.countByOrganizationId(orgId);
        long occ = checkInRepository.countActiveOccupancy(orgId, LocalDateTime.now().minusMinutes(OCCUPANCY_WINDOW_MINUTES));
        return toSummaryDTO(org, member, members, occ);
    }

    private void checkSeatCapForNewMember(Organization org) {
        int effectiveMax = org.effectiveSubscriptionTier().getMaxMembers();
        long activeSeats = memberRepository.countActiveMemberSeats(org.getId());
        if (activeSeats >= effectiveMax) {
            throw new BadRequestException("Esta organización ha alcanzado el límite de plazas activas (" + effectiveMax + ") de su plan actual.");
        }
    }

    // ------------------------------------------------------------------ Member Detail & B2B Dashboard

    @Transactional(readOnly = true)
    public OrganizationDetailDTO getOrganizationDetail(User user, Long orgId) {
        OrganizationMember myMember = accessGuard.requireMember(orgId, user.getId());
        Organization org = myMember.getOrganization();
        LocalDateTime now = LocalDateTime.now();
        LocalDateTime occupancySince = now.minusMinutes(OCCUPANCY_WINDOW_MINUTES);

        long memberCount = memberRepository.countByOrganizationId(orgId);
        long occupancy = checkInRepository.countActiveOccupancy(orgId, occupancySince);
        long checkInsToday = checkInRepository.countSince(orgId, LocalDate.now().atStartOfDay());
        int occupancyPct = computeOccupancyPct(occupancy, org.getMaxCapacity());

        // C-3: Redact club schedule, announcements, leaderboard, and coaching plan for PENDING/PAUSED/EXPIRED members!
        boolean canAccessClubContent = myMember.getMembershipStatus().canCheckIn();
        List<GymClassDTO> classDTOs = List.of();
        List<ClubAnnouncementDTO> announcements = List.of();
        List<ClubLeaderboardEntryDTO> leaderboard = List.of();
        MyCoachingPlanDTO myPlan = null;

        if (canAccessClubContent) {
            List<GymClass> classes = classRepository
                    .findByOrganizationIdAndCancelledFalseAndStartTimeAfterOrderByStartTimeAsc(orgId, now.minusHours(4));
            classDTOs = mapClasses(classes, user.getId());
            announcements = announcementService.listVisibleForMember(myMember, 15);
            leaderboard = buildLeaderboard(orgId, user.getId(), now.minusDays(30));
            myPlan = coachingCrmService.getMyPlanOrNull(myMember);
        }

        return OrganizationDetailDTO.builder()
                .organization(toSummaryDTO(org, myMember, memberCount, occupancy))
                .occupancyPercent(occupancyPct)
                .checkInsToday(checkInsToday)
                .upcomingClasses(classDTOs)
                .announcements(announcements)
                .leaderboard(leaderboard)
                .myCoachingPlan(myPlan)
                .build();
    }

    @Transactional(readOnly = true)
    public B2bDashboardDTO getB2bDashboard(User user, Long orgId) {
        OrganizationMember actor = accessGuard.requireStaff(orgId, user.getId());
        Organization org = actor.getOrganization();
        boolean canSeeFinancials = actor.getRole().canManageBillingAndSettings();
        boolean hasChurnRadar = org.effectiveSubscriptionTier().includes(OrganizationFeature.CHURN_RADAR);

        LocalDateTime now = LocalDateTime.now();
        LocalDateTime thirtyDaysAgo = now.minusDays(30);
        LocalDateTime occupancySince = now.minusMinutes(OCCUPANCY_WINDOW_MINUTES);

        List<OrganizationMember> members = memberRepository.findByOrganizationIdOrderByJoinedAtAsc(orgId);
        List<Long> userIds = members.stream().map(m -> m.getUser().getId()).toList();

        Map<Long, WorkoutStats> workoutStats = loadWorkoutStats(userIds, thirtyDaysAgo);
        Map<Long, LocalDateTime> lastWorkoutEver = loadLastWorkoutMap(userIds);
        Map<Long, CheckInStats> checkInStats = loadCheckInStats(orgId, thirtyDaysAgo);
        Map<Long, LocalDateTime> lastCheckInEver = loadLastCheckInEverMap(orgId);
        Map<Long, LocalDateTime> openCheckInsByUser = loadActiveOpenCheckInsMap(orgId, occupancySince);
        Map<Long, Integer> formScoreMap = loadAvgFormScores(userIds, thirtyDaysAgo);
        Map<Long, StreakDTO> streakMap = streakService.getStreaks(userIds);

        long activeMembers = 0, trialMembers = 0, expiredMembers = 0;
        long payingPoolCount = 0;
        long activeInLast14Days = 0;
        double estimatedMrr = 0.0;
        double mrrAtRisk = 0.0;
        double recoverableExpiredMrr = 0.0;
        int formScoreSum = 0;
        int formScoreCount = 0;

        List<OrganizationMemberDTO> memberDTOs = new ArrayList<>();
        for (OrganizationMember m : members) {
            Long uid = m.getUser().getId();
            boolean isStaffRole = m.getRole().canManageOperations();

            if (m.getMembershipStatus() == MembershipStatus.ACTIVE) {
                activeMembers++;
                if (!isStaffRole) {
                    estimatedMrr += m.getMonthlyPriceEur();
                }
            } else if (m.getMembershipStatus() == MembershipStatus.TRIAL) {
                trialMembers++;
            } else if (m.getMembershipStatus() == MembershipStatus.EXPIRED) {
                expiredMembers++;
                if (!isStaffRole) {
                    recoverableExpiredMrr += m.getMonthlyPriceEur();
                }
            }

            if (!isStaffRole && m.getMembershipStatus() != MembershipStatus.PENDING) {
                payingPoolCount++;
            }

            WorkoutStats ws = workoutStats.getOrDefault(uid, WorkoutStats.EMPTY);
            CheckInStats cs = checkInStats.getOrDefault(uid, CheckInStats.EMPTY);
            LocalDateTime lastActivity = latestOf(ws.lastFinishedAt, cs.lastCheckInAt,
                    lastWorkoutEver.get(uid), lastCheckInEver.get(uid));
            int daysInactive = lastActivity != null
                    ? (int) Math.max(0, Duration.between(lastActivity, now).toDays())
                    : (int) Math.max(0, Duration.between(m.getJoinedAt(), now).toDays());

            if (daysInactive <= 14 && (ws.sessions > 0 || cs.checkIns > 0)) {
                activeInLast14Days++;
            }

            Integer avgForm = formScoreMap.get(uid);
            if (avgForm != null) {
                formScoreSum += avgForm;
                formScoreCount++;
            }

            ChurnEvaluation churn = evaluateChurnRisk(m, daysInactive, ws.sessions + cs.checkIns, now);
            // P1-2: Separate mrrAtRiskEur (strictly ACTIVE + PAUSED at-risk, <= estimatedMrrEur) from recoverableExpiredMrrEur!
            if (!isStaffRole && churn.score >= 50
                    && (m.getMembershipStatus() == MembershipStatus.ACTIVE
                    || m.getMembershipStatus() == MembershipStatus.PAUSED)) {
                mrrAtRisk += m.getMonthlyPriceEur();
            }

            LocalDateTime checkedInSince = openCheckInsByUser.get(uid);
            memberDTOs.add(buildMemberDTO(m, canSeeFinancials, hasChurnRadar, lastActivity, ws.sessions, cs.checkIns,
                    avgForm, streakMap.get(uid).getCurrentStreak(), daysInactive, churn, checkedInSince));
        }

        // Unified at-risk radar: gated on CHURN_RADAR (PRO), strictly non-staff members with churnRiskScore >= 50
        List<OrganizationMemberDTO> atRiskMembers = hasChurnRadar
                ? memberDTOs.stream()
                        .filter(m -> !m.getRole().canManageOperations()
                                && m.getChurnRiskScore() != null && m.getChurnRiskScore() >= 50)
                        .sorted(Comparator.comparing(OrganizationMemberDTO::getChurnRiskScore).reversed())
                        .toList()
                : List.of();

        long liveOccupancy = checkInRepository.countActiveOccupancy(orgId, occupancySince);
        int occupancyPct = computeOccupancyPct(liveOccupancy, org.getMaxCapacity());
        long checkInsToday = checkInRepository.countSince(orgId, LocalDate.now().atStartOfDay());
        long checkIns7d = checkInRepository.countSince(orgId, now.minusDays(7));

        long total = members.size();
        long retainedPaying = members.stream()
                .filter(m -> !m.getRole().canManageOperations() && m.getMembershipStatus().canCheckIn())
                .count();
        double retentionPct = payingPoolCount == 0 ? 100.0
                : OrganizationAccessGuard.round1((retainedPaying * 100.0) / payingPoolCount);
        double participationPct = total == 0 ? 0.0
                : OrganizationAccessGuard.round1((activeInLast14Days * 100.0) / total);

        List<B2bDashboardDTO.RecentCheckInDTO> recentCheckIns = checkInRepository
                .findTop30ByOrganizationIdOrderByCheckedInAtDesc(orgId).stream()
                .limit(12)
                .map(c -> B2bDashboardDTO.RecentCheckInDTO.builder()
                        .id(c.getId())
                        .userId(c.getUser().getId())
                        .memberName(OrganizationAccessGuard.displayName(c.getUser()))
                        .method(c.getMethod())
                        .checkedInAt(c.getCheckedInAt())
                        .checkedOutAt(c.getCheckedOutAt())
                        .build())
                .toList();

        List<B2bDashboardDTO.DepartmentStatDTO> departments = buildDepartmentStats(memberDTOs);
        List<B2bDashboardDTO.PeakHourDTO> peakHours = buildPeakHours(orgId, now.minusDays(14));

        SubscriptionTier effectiveTier = org.effectiveSubscriptionTier();
        long activeMemberSeats = memberRepository.countActiveMemberSeats(orgId);
        long activeStaffSeats = memberRepository.countActiveStaffSeats(orgId);
        long childSites = organizationRepository.countByParentOrganizationId(orgId);

        double boundedMrrAtRisk = Math.min(estimatedMrr, mrrAtRisk);

        return B2bDashboardDTO.builder()
                .organization(toSummaryDTO(org, actor, total, liveOccupancy))
                .totalMembers(total)
                .activeMembers(activeMembers)
                .trialMembers(trialMembers)
                .expiredMembers(expiredMembers)
                .estimatedMrrEur(canSeeFinancials ? OrganizationAccessGuard.round1(estimatedMrr) : null)
                .mrrAtRiskEur(canSeeFinancials && hasChurnRadar ? OrganizationAccessGuard.round1(boundedMrrAtRisk) : null)
                .recoverableExpiredMrrEur(canSeeFinancials ? OrganizationAccessGuard.round1(recoverableExpiredMrr) : null)
                .saasPlanMonthlyEur(canSeeFinancials ? org.getSubscriptionTier().getMonthlySaaSPriceEur() : null)
                .liveOccupancy(liveOccupancy)
                .occupancyPercent(occupancyPct)
                .checkInsToday(checkInsToday)
                .checkInsLast7Days(checkIns7d)
                .retentionRatePct(retentionPct)
                .activeParticipationPct(participationPct)
                .avgVerifiedFormScore(formScoreCount > 0 ? Math.round((float) formScoreSum / formScoreCount) : null)
                .atRiskCount(hasChurnRadar ? atRiskMembers.size() : 0L)
                .activeMemberSeats(activeMemberSeats)
                .maxMemberSeats(effectiveTier.getMaxMembers())
                .activeStaffSeats(activeStaffSeats)
                .maxStaffSeats(effectiveTier.getMaxStaffSeats())
                .childSitesCount(childSites)
                .members(memberDTOs)
                .atRiskMembers(atRiskMembers)
                .recentCheckIns(recentCheckIns)
                .departments(departments)
                .peakHours(peakHours)
                .build();
    }

    // ------------------------------------------------------------------ Reception Kiosk Check-In & Check-Out

    @Transactional
    public CheckInResultDTO checkIn(User actor, Long orgId, CheckInRequest req) {
        boolean hasPassCode = req != null && req.getPassCode() != null && !req.getPassCode().isBlank();
        boolean hasOtherUser = req != null && req.getMemberUserId() != null && !req.getMemberUserId().equals(actor.getId());
        OrganizationMember actorMember;
        Organization org;
        boolean actorIsStaff;
        OrganizationMember target;
        String method;

        if (!hasPassCode && !hasOtherUser) {
            // Lock actor's own OrganizationMember row FIRST (avoids Hibernate L1 stale-read before FOR UPDATE!)
            target = memberRepository.findByOrganizationIdAndUserIdForUpdate(orgId, actor.getId())
                    .filter(m -> m.getMembershipStatus() != MembershipStatus.LEFT)
                    .orElseThrow(() -> new ForbiddenException("No perteneces a esta organización."));
            actorMember = target;
            org = actorMember.getOrganization();
            actorIsStaff = actorMember.getRole().canManageOperations()
                    && actorMember.getMembershipStatus().isStaffOperational();
            if (Boolean.FALSE.equals(org.getAllowSelfCheckIn())) {
                throw new ForbiddenException("El auto check-in está desactivado en este club. Valida tu Pase QR en recepción.");
            }
            // Server-controlled method on self check-in (cannot spoof QR/KIOSK)
            method = "SELF";
        } else {
            actorMember = accessGuard.requireMember(orgId, actor.getId());
            org = actorMember.getOrganization();
            actorIsStaff = actorMember.getRole().canManageOperations()
                    && actorMember.getMembershipStatus().isStaffOperational();
            if (hasPassCode) {
                if (!actorIsStaff) {
                    throw new ForbiddenException("Solo el personal activo del club puede validar pases de otros socios.");
                }
                String token = extractPassToken(req.getPassCode());
                // Lock target OrganizationMember FOR UPDATE to prevent concurrent anti-passback race!
                target = memberRepository.findByOrganizationIdAndPassTokenForUpdate(orgId, token)
                        .filter(m -> m.getMembershipStatus() != MembershipStatus.LEFT)
                        .orElseThrow(() -> new ResourceNotFoundException("Pase QR no reconocido en este club."));
                method = sanitizeStaffMethod(req.getMethod(), "QR");
            } else {
                if (!actorIsStaff) {
                    throw new ForbiddenException("Solo el personal activo del club puede fichar a otros socios.");
                }
                target = memberRepository.findByOrganizationIdAndUserIdForUpdate(orgId, req.getMemberUserId())
                        .filter(m -> m.getMembershipStatus() != MembershipStatus.LEFT)
                        .orElseThrow(() -> new ResourceNotFoundException("Socio no encontrado en esta organización."));
                method = sanitizeStaffMethod(req.getMethod(), "MANUAL");
            }
        }

        LocalDateTime now = LocalDateTime.now();
        LocalDateTime occupancySince = now.minusMinutes(OCCUPANCY_WINDOW_MINUTES);
        int streak = streakService.getStreak(target.getUser().getId()).getCurrentStreak();

        // C-2: NEVER expose churnRiskLevel/churnAlert on SELF check-in, and gate staff kiosk churnAlert on CHURN_RADAR!
        boolean showChurnAlert = !"SELF".equals(method) && actorIsStaff
                && org.effectiveSubscriptionTier().includes(OrganizationFeature.CHURN_RADAR);
        ChurnEvaluation churn = showChurnAlert ? evaluateSingleMemberChurn(orgId, target, now) : null;
        String churnLevel = churn != null ? churn.level : null;
        String churnAlert = (churn != null && ("HIGH".equals(churn.level) || "CRITICAL".equals(churn.level)))
                ? "¡Bienvenida prioritaria! " + churn.reason : null;

        if (!target.getMembershipStatus().canCheckIn()) {
            long occ = checkInRepository.countActiveOccupancy(orgId, occupancySince);
            int occPct = computeOccupancyPct(occ, org.getMaxCapacity());
            return CheckInResultDTO.builder()
                    .accessGranted(false)
                    .action("DENIED")
                    .alreadyCheckedIn(false)
                    .message("Acceso denegado: membresía en estado " + target.getMembershipStatus().name())
                    .memberUserId(target.getUser().getId())
                    .memberName(OrganizationAccessGuard.displayName(target.getUser()))
                    .planName(target.getPlanName())
                    .membershipStatus(target.getMembershipStatus())
                    .method(method)
                    .checkedInAt(now)
                    .currentOccupancy(occ)
                    .maxCapacity(org.getMaxCapacity())
                    .occupancyPercent(occPct)
                    .capacityWarning(occPct >= 85)
                    .currentStreak(streak)
                    .churnRiskLevel(churnLevel)
                    .churnAlert(churnAlert)
                    .waiverRequired(false)
                    .parqClearanceStatus(target.getParqClearanceStatus())
                    .build();
        }

        // Enterprise #1: Digital Waiver & PAR-Q+ access gate (with audited staff override)
        if (Boolean.TRUE.equals(org.getRequireWaiverForAccess()) && !waiverService.hasValidWaiverClearance(org, target)) {
            boolean staffOverride = actorIsStaff && !"SELF".equals(method)
                    && req != null && Boolean.TRUE.equals(req.getOverrideWaiver());
            if (!staffOverride) {
                long occ = checkInRepository.countActiveOccupancy(orgId, occupancySince);
                int occPct = computeOccupancyPct(occ, org.getMaxCapacity());
                String reasonMsg = "MEDICAL_REVIEW_REQUIRED".equalsIgnoreCase(target.getParqClearanceStatus())
                        ? "Acceso retenido: cuestionario PAR-Q+ pendiente de revisión médica por dirección."
                        : "Acceso retenido: firma obligatoria de la exención digital y cuestionario PAR-Q+ pendiente.";
                return CheckInResultDTO.builder()
                        .accessGranted(false)
                        .action("WAIVER_REQUIRED")
                        .alreadyCheckedIn(false)
                        .message(reasonMsg)
                        .memberUserId(target.getUser().getId())
                        .memberName(OrganizationAccessGuard.displayName(target.getUser()))
                        .planName(target.getPlanName())
                        .membershipStatus(target.getMembershipStatus())
                        .method(method)
                        .checkedInAt(now)
                        .currentOccupancy(occ)
                        .maxCapacity(org.getMaxCapacity())
                        .occupancyPercent(occPct)
                        .capacityWarning(occPct >= 85)
                        .currentStreak(streak)
                        .churnRiskLevel(churnLevel)
                        .churnAlert(churnAlert)
                        .waiverRequired(true)
                        .parqClearanceStatus(target.getParqClearanceStatus())
                        .build();
            }
            auditService.record(org, actor, "KIOSK_WAIVER_OVERRIDDEN", "MEMBER", target.getUser().getId(),
                    "Anulación manual de bloqueo por exención digital/PAR-Q+ para "
                            + OrganizationAccessGuard.displayName(target.getUser()),
                    Map.of("method", method, "parqStatus",
                            target.getParqClearanceStatus() != null ? target.getParqClearanceStatus() : "PENDING"));
        }

        // P0-7: 5-minute anti-passback regardless of checkedOutAt (blocks 0-second check-out -> check-in farming!)
        List<GymCheckIn> recentAny = checkInRepository.findRecentAnyCheckIns(
                orgId, target.getUser().getId(), now.minusMinutes(ANTI_PASSBACK_MINUTES));
        if (!recentAny.isEmpty()) {
            long occ = checkInRepository.countActiveOccupancy(orgId, occupancySince);
            int occPct = computeOccupancyPct(occ, org.getMaxCapacity());
            return CheckInResultDTO.builder()
                    .accessGranted(true)
                    .action("ALREADY_CHECKED_IN")
                    .alreadyCheckedIn(true)
                    .message("Entrada ya registrada hace unos instantes · ¡Buen entrenamiento, "
                            + OrganizationAccessGuard.displayName(target.getUser()) + "!")
                    .memberUserId(target.getUser().getId())
                    .memberName(OrganizationAccessGuard.displayName(target.getUser()))
                    .planName(target.getPlanName())
                    .membershipStatus(target.getMembershipStatus())
                    .method(recentAny.get(0).getMethod())
                    .checkedInAt(recentAny.get(0).getCheckedInAt())
                    .currentOccupancy(occ)
                    .maxCapacity(org.getMaxCapacity())
                    .occupancyPercent(occPct)
                    .capacityWarning(occPct >= 85)
                    .currentStreak(streak)
                    .churnRiskLevel(churnLevel)
                    .churnAlert(churnAlert)
                    .waiverRequired(false)
                    .parqClearanceStatus(target.getParqClearanceStatus())
                    .build();
        }

        // P0-7: Additional SELF check-in abuse guards (90m duplicate window + max 2 SELF check-ins/day)
        if ("SELF".equals(method)) {
            List<GymCheckIn> recentSelf = checkInRepository.findRecentSelfCheckIns(
                    orgId, target.getUser().getId(), occupancySince);
            if (!recentSelf.isEmpty()) {
                long occ = checkInRepository.countActiveOccupancy(orgId, occupancySince);
                int occPct = computeOccupancyPct(occ, org.getMaxCapacity());
                return CheckInResultDTO.builder()
                        .accessGranted(true)
                        .action("ALREADY_CHECKED_IN")
                        .alreadyCheckedIn(true)
                        .message("Ya registraste una auto-entrada en los últimos 90 minutos.")
                        .memberUserId(target.getUser().getId())
                        .memberName(OrganizationAccessGuard.displayName(target.getUser()))
                        .planName(target.getPlanName())
                        .membershipStatus(target.getMembershipStatus())
                        .method("SELF")
                        .checkedInAt(recentSelf.get(0).getCheckedInAt())
                        .currentOccupancy(occ)
                        .maxCapacity(org.getMaxCapacity())
                        .occupancyPercent(occPct)
                        .capacityWarning(occPct >= 85)
                        .currentStreak(streak)
                        .waiverRequired(false)
                        .parqClearanceStatus(target.getParqClearanceStatus())
                        .build();
            }
            long selfToday = checkInRepository.countSelfCheckInsSince(
                    orgId, target.getUser().getId(), LocalDate.now().atStartOfDay());
            if (selfToday >= MAX_SELF_CHECKINS_PER_DAY) {
                throw new BadRequestException("Has alcanzado el límite de " + MAX_SELF_CHECKINS_PER_DAY
                        + " auto check-ins diarios. Valida tu Pase QR en recepción si vuelves a entrar.");
            }
        }

        GymCheckIn checkIn = GymCheckIn.builder()
                .organization(org)
                .user(target.getUser())
                .checkedInByUserId(actor.getId())
                .method(method)
                .checkedInAt(now)
                .build();
        checkInRepository.saveAndFlush(checkIn);

        // Update write-path org check-in challenge progress (strictly zero GET writes!)
        challengeService.updateProgressForCheckIn(orgId, target.getUser().getId());

        long occ = checkInRepository.countActiveOccupancy(orgId, occupancySince);
        int occPct = computeOccupancyPct(occ, org.getMaxCapacity());

        publishStaffEventAfterCommit(orgId, "CHECK_IN",
                OrganizationAccessGuard.displayName(target.getUser()) + " fichó entrada",
                actor.getId(), target.getUser().getId(), occ, occPct);
        publishPublicEventAfterCommit(orgId, "OCCUPANCY_UPDATED",
                "Aforo actualizado", null, occ, occPct);

        return CheckInResultDTO.builder()
                .accessGranted(true)
                .action("CHECK_IN")
                .alreadyCheckedIn(false)
                .message("Acceso concedido · ¡Buen entrenamiento, " + OrganizationAccessGuard.displayName(target.getUser()) + "!")
                .memberUserId(target.getUser().getId())
                .memberName(OrganizationAccessGuard.displayName(target.getUser()))
                .planName(target.getPlanName())
                .membershipStatus(target.getMembershipStatus())
                .method(method)
                .checkedInAt(now)
                .currentOccupancy(occ)
                .maxCapacity(org.getMaxCapacity())
                .occupancyPercent(occPct)
                .capacityWarning(occPct >= 85)
                .currentStreak(streak)
                .churnRiskLevel(churnLevel)
                .churnAlert(churnAlert)
                .waiverRequired(false)
                .parqClearanceStatus(target.getParqClearanceStatus())
                .build();
    }

    @Transactional
    public CheckInResultDTO checkOut(User actor, Long orgId, CheckInRequest req) {
        boolean hasPassCode = req != null && req.getPassCode() != null && !req.getPassCode().isBlank();
        boolean hasOtherUser = req != null && req.getMemberUserId() != null && !req.getMemberUserId().equals(actor.getId());
        OrganizationMember actorMember;
        Organization org;
        OrganizationMember target;

        if (!hasPassCode && !hasOtherUser) {
            target = memberRepository.findByOrganizationIdAndUserIdForUpdate(orgId, actor.getId())
                    .filter(m -> m.getMembershipStatus() != MembershipStatus.LEFT)
                    .orElseThrow(() -> new ForbiddenException("No perteneces a esta organización."));
            actorMember = target;
            org = actorMember.getOrganization();
            if (!actorMember.getMembershipStatus().canCheckIn()) {
                throw new ForbiddenException("Tu membresía no está activa para registrar salidas.");
            }
        } else {
            actorMember = accessGuard.requireMember(orgId, actor.getId());
            org = actorMember.getOrganization();
            boolean actorIsStaff = actorMember.getRole().canManageOperations()
                    && actorMember.getMembershipStatus().isStaffOperational();
            if (hasPassCode) {
                if (!actorIsStaff) {
                    throw new ForbiddenException("Solo el personal activo del club puede registrar salidas de otros socios.");
                }
                String token = extractPassToken(req.getPassCode());
                target = memberRepository.findByOrganizationIdAndPassTokenForUpdate(orgId, token)
                        .filter(m -> m.getMembershipStatus() != MembershipStatus.LEFT)
                        .orElseThrow(() -> new ResourceNotFoundException("Pase QR no reconocido en este club."));
            } else {
                if (!actorIsStaff) {
                    throw new ForbiddenException("Solo el personal activo del club puede registrar salidas de otros socios.");
                }
                target = memberRepository.findByOrganizationIdAndUserIdForUpdate(orgId, req.getMemberUserId())
                        .filter(m -> m.getMembershipStatus() != MembershipStatus.LEFT)
                        .orElseThrow(() -> new ResourceNotFoundException("Socio no encontrado en esta organización."));
            }
        }

        LocalDateTime now = LocalDateTime.now();
        int closed = checkInRepository.closeAllOpenCheckIns(orgId, target.getUser().getId(), now);

        long occ = checkInRepository.countActiveOccupancy(orgId, now.minusMinutes(OCCUPANCY_WINDOW_MINUTES));
        int occPct = computeOccupancyPct(occ, org.getMaxCapacity());
        int streak = streakService.getStreak(target.getUser().getId()).getCurrentStreak();

        if (closed > 0) {
            publishStaffEventAfterCommit(orgId, "CHECK_OUT",
                    OrganizationAccessGuard.displayName(target.getUser()) + " registró salida",
                    actor.getId(), target.getUser().getId(), occ, occPct);
            publishPublicEventAfterCommit(orgId, "OCCUPANCY_UPDATED",
                    "Aforo actualizado", null, occ, occPct);
        }

        return CheckInResultDTO.builder()
                .accessGranted(true)
                .action("CHECK_OUT")
                .alreadyCheckedIn(false)
                .message(closed > 0
                        ? "Salida registrada · ¡Hasta la próxima, " + OrganizationAccessGuard.displayName(target.getUser()) + "!"
                        : "No tenías ninguna entrada abierta en este momento.")
                .memberUserId(target.getUser().getId())
                .memberName(OrganizationAccessGuard.displayName(target.getUser()))
                .planName(target.getPlanName())
                .membershipStatus(target.getMembershipStatus())
                .method("CHECK_OUT")
                .checkedInAt(now)
                .currentOccupancy(occ)
                .maxCapacity(org.getMaxCapacity())
                .occupancyPercent(occPct)
                .capacityWarning(occPct >= 85)
                .currentStreak(streak)
                .waiverRequired(false)
                .parqClearanceStatus(target.getParqClearanceStatus())
                .build();
    }

    // ------------------------------------------------------------------ Classes & Bookings (Pessimistic Lock)

    @Transactional
    public GymClassDTO createClass(User actor, Long orgId, CreateGymClassRequest req) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        User coachUser = null;
        if (req.getCoachUserId() != null) {
            coachUser = memberRepository.findByOrganizationIdAndUserId(orgId, req.getCoachUserId())
                    .filter(m -> m.getRole().canManageOperations() && m.getMembershipStatus().isStaffOperational())
                    .map(OrganizationMember::getUser)
                    .orElseThrow(() -> new BadRequestException("El entrenador indicado no es personal activo de este club."));
        }

        GymClass gymClass = GymClass.builder()
                .organization(staff.getOrganization())
                .title(req.getTitle().trim())
                .description(OrganizationAccessGuard.trimOrNull(req.getDescription()))
                .category(req.getCategory().trim().toUpperCase(Locale.ROOT))
                .coachName(req.getCoachName().trim())
                .coachUser(coachUser)
                .room(OrganizationAccessGuard.trimOrNull(req.getRoom()))
                .startTime(req.getStartTime())
                .durationMinutes(req.getDurationMinutes() != null ? req.getDurationMinutes() : 50)
                .capacity(req.getCapacity() != null ? req.getCapacity() : 20)
                .cancelled(false)
                .createdBy(actor)
                .createdAt(LocalDateTime.now())
                .build();
        gymClass = classRepository.save(gymClass);

        publishPublicEventAfterCommit(orgId, "CLASS_CREATED", "Nueva clase: " + gymClass.getTitle(),
                gymClass.getId(), null, null);
        return mapClasses(List.of(gymClass), actor.getId()).get(0);
    }

    @Transactional
    public List<GymClassDTO> createRecurringClasses(User actor, Long orgId, CreateRecurringClassesRequest req) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        User coachUser = null;
        if (req.getCoachUserId() != null) {
            coachUser = memberRepository.findByOrganizationIdAndUserId(orgId, req.getCoachUserId())
                    .filter(m -> m.getRole().canManageOperations() && m.getMembershipStatus().isStaffOperational())
                    .map(OrganizationMember::getUser)
                    .orElseThrow(() -> new BadRequestException("El entrenador indicado no es personal activo de este club."));
        }

        LocalDate today = LocalDate.now();
        LocalDate startDate = req.getStartDate();
        if (startDate.isBefore(today)) {
            throw new BadRequestException("La fecha de inicio de la serie recurrente debe ser hoy o futura.");
        }
        LocalTime startTimeOfDay;
        try {
            startTimeOfDay = LocalTime.parse(req.getStartTimeOfDay().trim());
        } catch (Exception ex) {
            throw new BadRequestException("Formato de hora inválido. Usa HH:mm.");
        }

        Set<Integer> allowedDays = new LinkedHashSet<>();
        for (Integer d : req.getDaysOfWeek()) {
            if (d == null || d < 1 || d > 7) {
                throw new BadRequestException("Los días de la semana deben estar entre 1 (Lunes) y 7 (Domingo).");
            }
            allowedDays.add(d);
        }
        if (allowedDays.isEmpty()) {
            throw new BadRequestException("Selecciona al menos un día de la semana.");
        }

        LocalDateTime now = LocalDateTime.now();
        int spanDays = req.getWeeks() * 7;
        List<LocalDateTime> occurrences = new ArrayList<>();
        for (int offset = 0; offset < spanDays; offset++) {
            LocalDate date = startDate.plusDays(offset);
            if (allowedDays.contains(date.getDayOfWeek().getValue())) {
                LocalDateTime slot = date.atTime(startTimeOfDay);
                if (!slot.isAfter(now)) {
                    throw new BadRequestException("Todas las sesiones recurrentes deben programarse en el futuro.");
                }
                occurrences.add(slot);
            }
        }

        if (occurrences.isEmpty()) {
            throw new BadRequestException("No se generaron sesiones con la configuración indicada.");
        }
        if (occurrences.size() > MAX_RECURRING_CLASSES_PER_BATCH) {
            throw new BadRequestException("El máximo permitido por lote es de " + MAX_RECURRING_CLASSES_PER_BATCH + " sesiones recurrentes.");
        }

        String recurrenceGroupId = UUID.randomUUID().toString();
        String title = req.getTitle().trim();
        String description = OrganizationAccessGuard.trimOrNull(req.getDescription());
        String category = req.getCategory().trim().toUpperCase(Locale.ROOT);
        String coachName = req.getCoachName().trim();
        String room = OrganizationAccessGuard.trimOrNull(req.getRoom());
        int duration = req.getDurationMinutes() != null ? req.getDurationMinutes() : 50;
        int capacity = req.getCapacity() != null ? req.getCapacity() : 20;

        List<GymClass> toSave = new ArrayList<>(occurrences.size());
        for (LocalDateTime slot : occurrences) {
            toSave.add(GymClass.builder()
                    .organization(staff.getOrganization())
                    .title(title)
                    .description(description)
                    .category(category)
                    .coachName(coachName)
                    .coachUser(coachUser)
                    .room(room)
                    .startTime(slot)
                    .durationMinutes(duration)
                    .capacity(capacity)
                    .cancelled(false)
                    .recurrenceGroupId(recurrenceGroupId)
                    .createdBy(actor)
                    .createdAt(now)
                    .build());
        }
        List<GymClass> saved = classRepository.saveAllAndFlush(toSave);

        publishPublicEventAfterCommit(orgId, "RECURRING_CLASSES_CREATED",
                "Serie programada: " + saved.size() + " sesiones de " + title,
                saved.get(0).getId(), null, null);

        return mapClasses(saved, actor.getId());
    }

    @Transactional(readOnly = true)
    public ClassRosterDTO getClassRoster(User actor, Long orgId, Long classId) {
        accessGuard.requireStaff(orgId, actor.getId());
        GymClass gymClass = classRepository.findByIdAndOrganizationId(classId, orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Clase no encontrada"));
        return buildClassRosterDTO(orgId, gymClass, actor.getId());
    }

    @Transactional
    public ClassRosterDTO markClassAttendance(User actor, Long orgId, Long classId, MarkAttendanceRequest req) {
        accessGuard.requireStaff(orgId, actor.getId());
        GymClass gymClass = classRepository.findByIdAndOrganizationIdForUpdate(classId, orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Clase no encontrada"));
        if (Boolean.TRUE.equals(gymClass.getCancelled())) {
            throw new BadRequestException("No se puede marcar asistencia en una clase cancelada.");
        }
        GymClassBooking booking = bookingRepository.findByGymClassIdAndUserId(classId, req.getUserId())
                .orElseThrow(() -> new ResourceNotFoundException("Reserva no encontrada para este socio en esta clase."));

        if (booking.getStatus() == BookingStatus.CANCELLED || booking.getStatus() == BookingStatus.WAITLISTED) {
            throw new BadRequestException("Solo se puede registrar asistencia a reservas confirmadas.");
        }

        BookingStatus nextStatus = Boolean.TRUE.equals(req.getAttended())
                ? BookingStatus.ATTENDED : BookingStatus.NO_SHOW;
        booking.setStatus(nextStatus);
        booking.setAttendanceMarkedAt(LocalDateTime.now());
        booking.setAttendanceMarkedByUserId(actor.getId());
        bookingRepository.saveAndFlush(booking);

        publishStaffEventAfterCommit(orgId, "CLASS_ATTENDANCE_MARKED",
                "Asistencia registrada (" + nextStatus.name() + ") en " + gymClass.getTitle(),
                actor.getId(), classId, null, null);

        return buildClassRosterDTO(orgId, gymClass, actor.getId());
    }

    private ClassRosterDTO buildClassRosterDTO(Long orgId, GymClass gymClass, Long actorId) {
        List<GymClassBooking> allBookings = bookingRepository.findByGymClassIdOrderByBookedAtAsc(gymClass.getId());
        List<GymClassBooking> activeBookings = allBookings.stream()
                .filter(b -> b.getStatus() != BookingStatus.CANCELLED)
                .toList();

        List<Long> userIds = activeBookings.stream().map(b -> b.getUser().getId()).distinct().toList();
        Map<Long, MembershipStatus> membershipMap = new HashMap<>();
        if (!userIds.isEmpty()) {
            for (OrganizationMember m : memberRepository.findByOrganizationIdAndUserIdIn(orgId, userIds)) {
                membershipMap.put(m.getUser().getId(), m.getMembershipStatus());
            }
        }

        long confirmedCount = 0;
        long waitlistCount = 0;
        long attendedCount = 0;
        long noShowCount = 0;
        List<ClassAttendeeDTO> attendees = new ArrayList<>(activeBookings.size());

        for (GymClassBooking b : activeBookings) {
            switch (b.getStatus()) {
                case CONFIRMED -> confirmedCount++;
                case WAITLISTED -> waitlistCount++;
                case ATTENDED -> attendedCount++;
                case NO_SHOW -> noShowCount++;
                default -> {}
            }
            User u = b.getUser();
            attendees.add(ClassAttendeeDTO.builder()
                    .userId(u.getId())
                    .displayName(OrganizationAccessGuard.displayName(u))
                    .username(u.getUsername())
                    .profileImageUrl(u.getProfileImageUrl())
                    .status(b.getStatus())
                    .membershipStatus(membershipMap.get(u.getId()))
                    .bookedAt(b.getBookedAt())
                    .attendanceMarkedAt(b.getAttendanceMarkedAt())
                    .build());
        }

        attendees.sort(Comparator
                .comparingInt((ClassAttendeeDTO a) -> rosterStatusOrder(a.getStatus()))
                .thenComparing(ClassAttendeeDTO::getBookedAt, Comparator.nullsLast(Comparator.naturalOrder())));

        GymClassDTO classInfo = mapClasses(List.of(gymClass), actorId).get(0);
        return ClassRosterDTO.builder()
                .classInfo(classInfo)
                .confirmedCount(confirmedCount)
                .waitlistCount(waitlistCount)
                .attendedCount(attendedCount)
                .noShowCount(noShowCount)
                .attendees(attendees)
                .build();
    }

    private static int rosterStatusOrder(BookingStatus status) {
        if (status == null) return 99;
        return switch (status) {
            case ATTENDED -> 0;
            case CONFIRMED -> 1;
            case NO_SHOW -> 2;
            case WAITLISTED -> 3;
            case CANCELLED -> 4;
        };
    }

    @Transactional
    public void cancelClass(User actor, Long orgId, Long classId) {
        accessGuard.requireStaff(orgId, actor.getId());
        GymClass gymClass = classRepository.findByIdAndOrganizationIdForUpdate(classId, orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Clase no encontrada"));
        gymClass.setCancelled(true);
        classRepository.save(gymClass);

        publishPublicEventAfterCommit(orgId, "CLASS_CANCELLED", "Clase cancelada: " + gymClass.getTitle(),
                classId, null, null);
    }

    @Transactional
    public GymClassDTO bookClass(User user, Long orgId, Long classId) {
        OrganizationMember member = accessGuard.requireMember(orgId, user.getId());
        if (!member.getMembershipStatus().canCheckIn()) {
            throw new BadRequestException("Tu membresía no está activa para reservar clases.");
        }
        GymClass gymClass = classRepository.findByIdAndOrganizationIdForUpdate(classId, orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Clase no encontrada"));
        if (Boolean.TRUE.equals(gymClass.getCancelled())) {
            throw new BadRequestException("Esta clase ha sido cancelada.");
        }
        if (gymClass.getStartTime().isBefore(LocalDateTime.now().minusMinutes(15))) {
            throw new BadRequestException("Esta clase ya ha finalizado o comenzado hace demasiado tiempo.");
        }

        Optional<GymClassBooking> existing = bookingRepository.findByGymClassIdAndUserId(classId, user.getId());
        if (existing.isPresent() && existing.get().getStatus() != BookingStatus.CANCELLED) {
            return mapClasses(List.of(gymClass), user.getId()).get(0);
        }

        long confirmedCount = bookingRepository.countByGymClassIdAndStatusIn(classId, OCCUPIED_BOOKING_STATUSES);
        BookingStatus nextStatus = confirmedCount < gymClass.getCapacity()
                ? BookingStatus.CONFIRMED : BookingStatus.WAITLISTED;

        GymClassBooking booking = existing.orElseGet(() -> GymClassBooking.builder()
                .gymClass(gymClass)
                .user(user)
                .build());
        booking.setStatus(nextStatus);
        booking.setBookedAt(LocalDateTime.now());
        booking.setAttendanceMarkedAt(null);
        booking.setAttendanceMarkedByUserId(null);
        bookingRepository.save(booking);

        publishStaffEventAfterCommit(orgId, "CLASS_BOOKED",
                OrganizationAccessGuard.displayName(user) + " reservó " + gymClass.getTitle(),
                user.getId(), classId, null, null);
        publishPublicEventAfterCommit(orgId, "SCHEDULE_UPDATED", "Horario actualizado", classId, null, null);
        return mapClasses(List.of(gymClass), user.getId()).get(0);
    }

    @Transactional
    public GymClassDTO cancelBooking(User user, Long orgId, Long classId) {
        accessGuard.requireMember(orgId, user.getId());
        GymClass gymClass = classRepository.findByIdAndOrganizationIdForUpdate(classId, orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Clase no encontrada"));

        GymClassBooking booking = bookingRepository.findByGymClassIdAndUserId(classId, user.getId())
                .orElseThrow(() -> new ResourceNotFoundException("No tienes reserva en esta clase"));

        if (booking.getStatus() == BookingStatus.ATTENDED || booking.getStatus() == BookingStatus.NO_SHOW) {
            throw new BadRequestException("No puedes cancelar una reserva cuya asistencia ya ha sido registrada.");
        }
        if (gymClass.getStartTime().isBefore(LocalDateTime.now())) {
            throw new BadRequestException("No puedes cancelar una reserva de una clase ya iniciada o finalizada.");
        }

        boolean wasConfirmed = booking.getStatus() == BookingStatus.CONFIRMED;
        booking.setStatus(BookingStatus.CANCELLED);
        bookingRepository.save(booking);

        if (wasConfirmed) {
            promoteNextEligibleWaitlist(orgId, gymClass);
        }

        publishStaffEventAfterCommit(orgId, "BOOKING_CANCELLED",
                OrganizationAccessGuard.displayName(user) + " liberó plaza en " + gymClass.getTitle(),
                user.getId(), classId, null, null);
        publishPublicEventAfterCommit(orgId, "SCHEDULE_UPDATED", "Horario actualizado", classId, null, null);
        return mapClasses(List.of(gymClass), user.getId()).get(0);
    }

    private void promoteNextEligibleWaitlist(Long orgId, GymClass gymClass) {
        long confirmedCount = bookingRepository.countByGymClassIdAndStatusIn(
                gymClass.getId(), OCCUPIED_BOOKING_STATUSES);
        if (confirmedCount >= gymClass.getCapacity()) {
            return;
        }
        List<GymClassBooking> waitlist = bookingRepository
                .findByGymClassIdAndStatusOrderByBookedAtAsc(gymClass.getId(), BookingStatus.WAITLISTED);
        for (GymClassBooking candidate : waitlist) {
            Optional<OrganizationMember> m = memberRepository.findByOrganizationIdAndUserId(
                    orgId, candidate.getUser().getId());
            if (m.isPresent() && m.get().getMembershipStatus().canCheckIn()) {
                candidate.setStatus(BookingStatus.CONFIRMED);
                bookingRepository.save(candidate);
                return;
            }
        }
    }

    // ------------------------------------------------------------------ Announcements

    @Transactional
    public ClubAnnouncementDTO createAnnouncement(User actor, Long orgId, CreateAnnouncementRequest req) {
        return announcementService.createAnnouncement(actor, orgId, req, null);
    }

    // ------------------------------------------------------------------ Member Management, Removal & Ownership Transfer

    @Transactional
    public OrganizationMemberDTO updateMember(User actor, Long orgId, Long memberUserId, UpdateMemberRequest req) {
        // Acquire Organization FOR UPDATE BEFORE RBAC checks so concurrent role/status/seat checks never read stale state!
        Organization org = organizationRepository.findByIdForUpdate(orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Organización no encontrada"));
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        OrganizationMember target = memberRepository.findByOrganizationIdAndUserId(orgId, memberUserId)
                .orElseThrow(() -> new ResourceNotFoundException("Miembro no encontrado"));

        // C-4: FORBID staff from directly transitioning LEFT -> ACTIVE (require user-initiated rejoin!)
        if (target.getMembershipStatus() == MembershipStatus.LEFT) {
            throw new BadRequestException(
                    "No se puede reactivar directamente un miembro dado de baja (LEFT); el usuario debe volver a unirse por iniciativa propia.");
        }

        boolean isSelf = target.getUser().getId().equals(actor.getId());
        boolean touchesProtectedFields = req.getRole() != null
                || req.getMembershipStatus() != null
                || req.getPlanName() != null
                || req.getMonthlyPriceEur() != null
                || req.getRenewalDate() != null;

        // 1. Forbid self-edits of role or billing/status fields
        if (isSelf && touchesProtectedFields) {
            throw new ForbiddenException("No puedes modificar tu propio rol, estado de membresía ni tarifa.");
        }

        // 2. Enforce strict RBAC role hierarchy on other users
        if (!isSelf) {
            if (staff.getRole() == OrganizationRole.COACH && target.getRole() != OrganizationRole.MEMBER) {
                throw new ForbiddenException("Un entrenador solo puede gestionar miembros estándar.");
            }
            if (staff.getRole() == OrganizationRole.ADMIN
                    && (target.getRole() == OrganizationRole.OWNER || target.getRole() == OrganizationRole.ADMIN)) {
                throw new ForbiddenException("Solo el propietario puede gestionar a dirección o administradores.");
            }
        }

        // 3. Restrict billing/status/role edits strictly to OWNER/ADMIN (COACH cannot tamper with fees/status/roles!)
        if (touchesProtectedFields && !staff.getRole().canManageBillingAndSettings()) {
            throw new ForbiddenException("Solo dirección (Propietario o Admin) puede modificar roles, cuotas o estados de membresía.");
        }

        OrganizationRole prevRole = target.getRole();
        MembershipStatus prevStatus = target.getMembershipStatus();
        OrganizationRole nextRole = req.getRole() != null ? req.getRole() : prevRole;
        MembershipStatus nextStatus = req.getMembershipStatus() != null ? req.getMembershipStatus() : prevStatus;

        if (req.getRole() != null) {
            if (req.getRole() == OrganizationRole.OWNER && prevRole != OrganizationRole.OWNER) {
                throw new ForbiddenException("Usa la transferencia de propiedad para asignar un nuevo propietario principal.");
            }
            if (prevRole == OrganizationRole.OWNER && req.getRole() != OrganizationRole.OWNER) {
                throw new BadRequestException("No puedes quitar el rol de propietario principal.");
            }
            if (req.getRole() == OrganizationRole.ADMIN && staff.getRole() != OrganizationRole.OWNER) {
                throw new ForbiddenException("Solo el propietario principal puede nombrar administradores.");
            }
        }
        if (req.getMembershipStatus() != null && req.getMembershipStatus() == MembershipStatus.LEFT) {
            throw new BadRequestException("Usa la acción de baja de miembro para archivar un socio.");
        }

        // Enforce active member & active staff seat caps on EVERY transition that consumes a seat!
        boolean wasActiveMemberSeat = prevRole == OrganizationRole.MEMBER && prevStatus.countsAsActiveSeat();
        boolean willBeActiveMemberSeat = nextRole == OrganizationRole.MEMBER && nextStatus.countsAsActiveSeat();
        if (!wasActiveMemberSeat && willBeActiveMemberSeat) {
            checkSeatCapForNewMember(org);
        }

        boolean wasActiveStaffSeat = prevRole.canManageOperations() && prevStatus.isStaffOperational();
        boolean willBeActiveStaffSeat = nextRole.canManageOperations() && nextStatus.isStaffOperational();
        if (!wasActiveStaffSeat && willBeActiveStaffSeat) {
            int maxStaff = org.effectiveSubscriptionTier().getMaxStaffSeats();
            long currentStaff = memberRepository.countActiveStaffSeats(orgId);
            if (currentStaff >= maxStaff) {
                throw new BadRequestException("Has alcanzado el límite de plazas de personal (" + maxStaff + ") de tu plan actual.");
            }
        }

        boolean demotedFromStaff = prevRole.canManageOperations() && !nextRole.canManageOperations();
        target.setRole(nextRole);
        if (req.getMembershipStatus() != null) {
            LocalDate today = LocalDate.now();
            boolean reactivatingFromInactive = (prevStatus == MembershipStatus.EXPIRED
                    || prevStatus == MembershipStatus.PAUSED
                    || prevStatus == MembershipStatus.PENDING)
                    && nextStatus.canCheckIn();
            if (reactivatingFromInactive && req.getRenewalDate() == null
                    && (target.getRenewalDate() == null || !target.getRenewalDate().isAfter(today))) {
                target.setRenewalDate(nextStatus == MembershipStatus.TRIAL
                        ? today.plusDays(TRIAL_DURATION_DAYS)
                        : today.plusMonths(1));
            }
            target.setMembershipStatus(nextStatus);
        }
        if (req.getPlanName() != null && !req.getPlanName().isBlank()) target.setPlanName(req.getPlanName().trim());
        if (req.getMonthlyPriceEur() != null) target.setMonthlyPriceEur(req.getMonthlyPriceEur());
        if (req.getDepartment() != null) target.setDepartment(OrganizationAccessGuard.trimOrNull(req.getDepartment()));
        if (req.getRenewalDate() != null) target.setRenewalDate(req.getRenewalDate());

        boolean canSeeFinancials = staff.getRole().canManageBillingAndSettings();
        target = memberRepository.saveAndFlush(target);
        if (demotedFromStaff) {
            memberRepository.clearAssignedCoach(orgId, memberUserId);
            target = memberRepository.findByOrganizationIdAndUserId(orgId, memberUserId).orElse(target);
        }

        if (prevRole != nextRole || prevStatus != nextStatus || req.getMonthlyPriceEur() != null) {
            auditService.record(org, actor, "MEMBER_UPDATED", "MEMBER", memberUserId,
                    "Actualizado " + OrganizationAccessGuard.displayName(target.getUser())
                            + " (" + prevRole + "/" + prevStatus + " -> " + nextRole + "/" + nextStatus + ")",
                    Map.of("prevRole", prevRole.name(), "nextRole", nextRole.name(),
                            "prevStatus", prevStatus.name(), "nextStatus", nextStatus.name()));
        }

        // Return single built DTO directly (no full B2B dashboard N+1 or self-demotion 403!)
        return buildSingleMemberDTO(org, target, canSeeFinancials);
    }

    @Transactional
    public void removeMember(User actor, Long orgId, Long memberUserId) {
        Organization org = organizationRepository.findByIdForUpdate(orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Organización no encontrada"));
        OrganizationMember admin = accessGuard.requireAdmin(orgId, actor.getId());
        OrganizationMember target = memberRepository.findByOrganizationIdAndUserId(orgId, memberUserId)
                .filter(m -> m.getMembershipStatus() != MembershipStatus.LEFT)
                .orElseThrow(() -> new ResourceNotFoundException("Miembro no encontrado en esta organización."));

        if (memberUserId.equals(actor.getId())) {
            throw new BadRequestException("No puedes eliminarte a ti mismo desde aquí; usa abandonar organización.");
        }
        if (target.getRole() == OrganizationRole.OWNER) {
            throw new ForbiddenException("No se puede dar de baja al propietario principal.");
        }
        if (admin.getRole() == OrganizationRole.ADMIN && target.getRole() == OrganizationRole.ADMIN) {
            throw new ForbiddenException("Solo el propietario principal puede dar de baja a otro administrador.");
        }

        boolean wasStaff = target.getRole().canManageOperations();
        cancelFutureBookingsForMember(orgId, memberUserId);
        checkInRepository.closeAllOpenCheckIns(orgId, memberUserId, LocalDateTime.now());
        challengeParticipantRepository.deleteByOrganizationIdAndUserId(orgId, memberUserId);

        // C-4: Revoke consent, rotate passToken, and wipe coach targets on removal!
        target.setRole(OrganizationRole.MEMBER);
        target.setAssignedCoach(null);
        target.setMembershipStatus(MembershipStatus.LEFT);
        target.setRenewalDate(SUSPENDED_SENTINEL_DATE);
        target.setShareWellnessAggregate(false);
        target.setShareWellnessWithCoach(false);
        target.setPassToken(generateToken(16));
        clearMemberCoachTargets(target);
        memberRepository.saveAndFlush(target);

        if (wasStaff) {
            memberRepository.clearAssignedCoach(orgId, memberUserId);
        }

        auditService.record(org, actor, "MEMBER_REMOVED", "MEMBER", memberUserId,
                "Dado de baja a " + OrganizationAccessGuard.displayName(target.getUser()),
                Map.of("removedUserId", memberUserId));
    }

    @Transactional
    public OrganizationSummaryDTO transferOwnership(User actor, Long orgId, TransferOwnershipRequest req) {
        Organization org = organizationRepository.findByIdForUpdate(orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Organización no encontrada"));
        OrganizationMember currentOwner = accessGuard.requireOwner(orgId, actor.getId());

        if (req.getNewOwnerUserId().equals(actor.getId())) {
            throw new BadRequestException("Ya eres el propietario principal de esta organización.");
        }
        OrganizationMember nextOwner = memberRepository.findByOrganizationIdAndUserId(orgId, req.getNewOwnerUserId())
                .filter(m -> m.getMembershipStatus() == MembershipStatus.ACTIVE)
                .orElseThrow(() -> new BadRequestException("El nuevo propietario debe ser un miembro activo de la organización."));

        // Check staff seat quota when promoting MEMBER -> OWNER (current owner becomes ADMIN -> net +1 staff seat!)
        if (!nextOwner.getRole().canManageOperations()) {
            int maxStaff = org.effectiveSubscriptionTier().getMaxStaffSeats();
            long currentStaff = memberRepository.countActiveStaffSeats(orgId);
            if (currentStaff >= maxStaff) {
                throw new BadRequestException("No hay plazas de personal disponibles (" + maxStaff
                        + ") para promover a este socio a propietario manteniendo tu plaza de administrador.");
            }
        }

        org.setOwner(nextOwner.getUser());
        org.setUpdatedAt(LocalDateTime.now());
        organizationRepository.save(org);

        nextOwner.setRole(OrganizationRole.OWNER);
        currentOwner.setRole(OrganizationRole.ADMIN);
        memberRepository.save(nextOwner);
        memberRepository.save(currentOwner);

        auditService.record(org, actor, "OWNERSHIP_TRANSFERRED", "MEMBER", nextOwner.getUser().getId(),
                "Propiedad transferida a " + OrganizationAccessGuard.displayName(nextOwner.getUser()),
                Map.of("previousOwnerId", actor.getId(), "newOwnerId", nextOwner.getUser().getId()));

        long count = memberRepository.countByOrganizationId(orgId);
        long occ = checkInRepository.countActiveOccupancy(orgId, LocalDateTime.now().minusMinutes(OCCUPANCY_WINDOW_MINUTES));
        return toSummaryDTO(org, currentOwner, count, occ);
    }

    @Transactional
    public void sendRetentionOutreach(User actor, Long orgId, Long memberUserId, OutreachRequest req) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.CHURN_RADAR);

        OrganizationMember target = memberRepository.findByOrganizationIdAndUserId(orgId, memberUserId)
                .filter(m -> m.getMembershipStatus() != MembershipStatus.LEFT)
                .orElseThrow(() -> new ResourceNotFoundException("Miembro no encontrado"));
        if (memberUserId.equals(actor.getId())) {
            throw new BadRequestException("No puedes enviarte un mensaje de seguimiento a ti mismo.");
        }
        if (target.getRole().canManageOperations()) {
            throw new ForbiddenException("No se puede enviar seguimiento de retención a personal o dirección.");
        }
        if (target.getMembershipStatus() == MembershipStatus.PENDING) {
            throw new BadRequestException("No se puede enviar seguimiento de retención a solicitudes pendientes.");
        }
        if (!staff.getRole().canManageBillingAndSettings()
                && (target.getAssignedCoach() == null || !target.getAssignedCoach().getId().equals(actor.getId()))) {
            throw new ForbiddenException("Solo dirección o el entrenador asignado pueden enviar seguimiento de retención a este socio.");
        }

        String prefix = "[" + org.getName() + "] ";
        String content = prefix + req.getMessage().trim();
        if (content.length() > ChatService.MAX_MESSAGE_LENGTH) {
            content = content.substring(0, ChatService.MAX_MESSAGE_LENGTH);
        }

        // Route through ChatService.sendMessage for real-time STOMP push delivery!
        chatService.sendMessage(actor.getId(), memberUserId, content);

        target.setLastOutreachAt(LocalDateTime.now());
        memberRepository.save(target);

        auditService.record(org, actor, "RETENTION_OUTREACH_SENT", "MEMBER", memberUserId,
                "Mensaje de retención enviado a " + OrganizationAccessGuard.displayName(target.getUser()),
                Map.of("targetUserId", memberUserId));
    }

    @Transactional
    public RoutineDTO assignRoutineToMember(User actor, Long orgId, Long memberUserId, AssignRoutineRequest req) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();
        OrganizationMember target = memberRepository.findByOrganizationIdAndUserId(orgId, memberUserId)
                .filter(m -> m.getMembershipStatus() != MembershipStatus.LEFT)
                .orElseThrow(() -> new ResourceNotFoundException("Miembro no encontrado"));
        if (target.getRole() != OrganizationRole.MEMBER) {
            throw new ForbiddenException("Solo se pueden asignar rutinas de coaching a socios estándar del club.");
        }
        if (target.getMembershipStatus() == MembershipStatus.PENDING) {
            throw new ForbiddenException("No se pueden asignar rutinas a solicitudes pendientes de aprobación.");
        }
        if (!staff.getRole().canManageBillingAndSettings()
                && (target.getAssignedCoach() == null || !target.getAssignedCoach().getId().equals(actor.getId()))) {
            throw new ForbiddenException("Solo dirección o el entrenador asignado pueden asignar rutinas a este socio.");
        }

        Routine template = routineRepository.findById(req.getRoutineId())
                .orElseThrow(() -> new ResourceNotFoundException("Rutina plantilla no encontrada"));
        boolean isOrgTemplate = Boolean.TRUE.equals(template.getIsClubTemplate())
                && template.getOrganization() != null
                && template.getOrganization().getId().equals(orgId);
        boolean canUseTemplate = Boolean.TRUE.equals(template.getIsPublic())
                || template.getCreator().getId().equals(actor.getId())
                || isOrgTemplate;
        if (!canUseTemplate) {
            throw new ForbiddenException("No tienes permiso para asignar esta rutina.");
        }

        // Ensure every exercise in the template is usable and accessible to the target member (catalog exercise or target's own)
        for (RoutineExercise re : template.getExercises()) {
            if (Boolean.TRUE.equals(re.getExercise().getArchived())) {
                throw new BadRequestException("La rutina contiene ejercicios archivados y no se puede asignar.");
            }
            boolean isDefault = Boolean.TRUE.equals(re.getExercise().getIsDefault());
            boolean ownedByTarget = re.getExercise().getCreatedBy() != null
                    && re.getExercise().getCreatedBy().getId().equals(memberUserId);
            if (!isDefault && !ownedByTarget) {
                throw new BadRequestException("La rutina contiene ejercicios privados que el socio no puede registrar. Usa ejercicios del catálogo.");
            }
        }

        String descBase = template.getDescription() != null ? template.getDescription().trim() : "";
        String coachTag = "Asignada por " + OrganizationAccessGuard.displayName(actor) + " (" + org.getName() + ")";
        String cleanNote = OrganizationAccessGuard.trimOrNull(req.getCoachNote());
        if (cleanNote != null) {
            coachTag += " · " + cleanNote;
        }
        String fullDesc = descBase.isEmpty() ? coachTag : descBase + " · " + coachTag;
        if (fullDesc.length() > 500) fullDesc = fullDesc.substring(0, 500);

        LocalDateTime now = LocalDateTime.now();
        Routine copy = Routine.builder()
                .creator(target.getUser())
                .name(template.getName())
                .description(fullDesc)
                .isPublic(false)
                .isClubTemplate(false)
                .assignedByUser(actor)
                .assignedByOrg(org)
                .sourceRoutine(template)
                .coachNote(cleanNote != null ? OrganizationAccessGuard.clamp(cleanNote, 400) : null)
                .targetDaysPerWeek(req.getTargetDaysPerWeek())
                .assignedAt(now)
                .build();
        List<RoutineExercise> exercises = template.getExercises().stream()
                .map(re -> RoutineExercise.builder()
                        .routine(copy)
                        .exercise(re.getExercise())
                        .orderIndex(re.getOrderIndex())
                        .targetSets(re.getTargetSets())
                        .targetReps(re.getTargetReps())
                        .targetWeight(re.getTargetWeight())
                        .restSeconds(re.getRestSeconds())
                        .supersetGroup(re.getSupersetGroup())
                        .notes(re.getNotes())
                        .build())
                .collect(Collectors.toList());
        copy.setExercises(exercises);
        Routine saved = routineRepository.save(copy);

        target.setLastCoachCheckinAt(now);
        memberRepository.save(target);

        if (Boolean.TRUE.equals(req.getNotifyViaChat()) && !memberUserId.equals(actor.getId())) {
            String msg = "[" + org.getName() + "] Te he asignado una nueva rutina: \"" + saved.getName() + "\""
                    + (cleanNote != null ? " · Nota: " + cleanNote : "");
            if (msg.length() > ChatService.MAX_MESSAGE_LENGTH) msg = msg.substring(0, ChatService.MAX_MESSAGE_LENGTH);
            chatService.sendMessage(actor.getId(), memberUserId, msg);
        }

        return RoutineService.toDTO(saved);
    }

    // ------------------------------------------------------------------ SaaS Plans, Trial, Quotes, Logo, Multi-Site

    public List<SubscriptionPlanDTO> getSubscriptionPlans() {
        return List.of(
                buildPlanDTO(SubscriptionTier.STARTER, "Starter", "Ideal para estudios y centros que empiezan", false),
                buildPlanDTO(SubscriptionTier.PRO, "Pro", "El motor completo para gimnasios y equipos de entrenadores", true),
                buildPlanDTO(SubscriptionTier.ENTERPRISE, "Enterprise", "Cadenas multi-sede y corporaciones con RRHH avanzado", false)
        );
    }

    private SubscriptionPlanDTO buildPlanDTO(SubscriptionTier tier, String name, String tagline, boolean recommended) {
        int savingsPct = (int) Math.round((1.0 - (tier.getAnnualSaaSPriceEur() / (tier.getMonthlySaaSPriceEur() * 12.0))) * 100.0);
        return SubscriptionPlanDTO.builder()
                .tier(tier)
                .name(name)
                .tagline(tagline)
                .monthlyPriceEur(tier.getMonthlySaaSPriceEur())
                .annualPriceEur(tier.getAnnualSaaSPriceEur())
                .annualSavingsPct(Math.max(0, savingsPct))
                .maxMemberSeats(tier.getMaxMembers())
                .maxStaffSeats(tier.getMaxStaffSeats())
                .features(tier.includedFeatures().stream().map(Enum::name).toList())
                .featureLabels(tier.includedFeatures().stream().map(OrganizationFeature::getLabel).toList())
                .recommended(recommended)
                .build();
    }

    @Transactional
    public OrganizationSummaryDTO updateSubscription(User actor, Long orgId, UpdateSubscriptionRequest req) {
        Organization org = organizationRepository.findByIdForUpdate(orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Organización no encontrada"));
        OrganizationMember owner = accessGuard.requireOwner(orgId, actor.getId());

        SubscriptionTier prevTier = org.getSubscriptionTier();
        if (req.getSubscriptionTier() != null && req.getSubscriptionTier() != org.getSubscriptionTier()) {
            SubscriptionTier nextTier = req.getSubscriptionTier();
            if (!selfServeTierSwitching && nextTier.ordinal() > org.getSubscriptionTier().ordinal()) {
                throw new BadRequestException("El cambio de plan requiere confirmación comercial. Solicita presupuesto en /api/organizations/quotes.");
            }
            // Downgrade safety checks
            if (nextTier.ordinal() < org.getSubscriptionTier().ordinal()) {
                long activeMembers = memberRepository.countActiveMemberSeats(orgId);
                if (activeMembers > nextTier.getMaxMembers()) {
                    throw new BadRequestException("No puedes bajar al plan " + nextTier.name() + ": tienes "
                            + activeMembers + " socios activos (límite " + nextTier.getMaxMembers() + ").");
                }
                long activeStaff = memberRepository.countActiveStaffSeats(orgId);
                if (activeStaff > nextTier.getMaxStaffSeats()) {
                    throw new BadRequestException("No puedes bajar al plan " + nextTier.name() + ": tienes "
                            + activeStaff + " miembros de personal (límite " + nextTier.getMaxStaffSeats() + ").");
                }
                if (!nextTier.includes(OrganizationFeature.MULTI_LOCATION)
                        && organizationRepository.countByParentOrganizationId(orgId) > 0) {
                    throw new BadRequestException("No puedes abandonar el plan ENTERPRISE mientras existan sedes hijas vinculadas.");
                }
            }
            org.setSubscriptionTier(nextTier);
            org.setMaxMembers(nextTier.getMaxMembers());
            if (org.getTrialTier() != null && nextTier.ordinal() >= org.getTrialTier().ordinal()) {
                org.setTrialTier(null);
            }
        }

        // Enforce CUSTOM_BRANDING (PRO) on non-default colors or custom tagline
        boolean touchesCustomBranding = (req.getBrandColor() != null
                && !req.getBrandColor().equalsIgnoreCase(org.getBrandColor())
                && !req.getBrandColor().equalsIgnoreCase(org.getOrgType().getDefaultBrandColor()))
                || (req.getSecondaryColor() != null
                && !req.getSecondaryColor().equalsIgnoreCase(org.getSecondaryColor())
                && !req.getSecondaryColor().equalsIgnoreCase(org.getOrgType().getDefaultSecondaryColor()))
                || (req.getTagline() != null && OrganizationAccessGuard.trimOrNull(req.getTagline()) != null
                && !Objects.equals(OrganizationAccessGuard.trimOrNull(req.getTagline()), org.getTagline()));
        if (touchesCustomBranding) {
            accessGuard.requireFeature(org, OrganizationFeature.CUSTOM_BRANDING);
        }

        if (req.getBillingCycle() != null) org.setBillingCycle(req.getBillingCycle().toUpperCase(Locale.ROOT));
        if (req.getBillingEmail() != null) org.setBillingEmail(OrganizationAccessGuard.trimOrNull(req.getBillingEmail()));
        if (req.getTagline() != null) org.setTagline(OrganizationAccessGuard.trimOrNull(req.getTagline()));
        if (req.getBrandColor() != null) org.setBrandColor(req.getBrandColor());
        if (req.getSecondaryColor() != null) org.setSecondaryColor(req.getSecondaryColor());
        if (req.getMaxCapacity() != null) org.setMaxCapacity(req.getMaxCapacity());
        if (req.getMonthlyFeeEur() != null) org.setMonthlyFeeEur(req.getMonthlyFeeEur());
        if (req.getDescription() != null) org.setDescription(OrganizationAccessGuard.trimOrNull(req.getDescription()));
        if (req.getDefaultDepartments() != null) org.setDefaultDepartments(OrganizationAccessGuard.trimOrNull(req.getDefaultDepartments()));
        if (req.getIsPublicDirectory() != null && !Boolean.TRUE.equals(org.getIsDemo())) {
            org.setIsPublicDirectory(req.getIsPublicDirectory());
        }
        if (req.getRequireJoinApproval() != null) org.setRequireJoinApproval(req.getRequireJoinApproval());
        if (req.getAllowSelfCheckIn() != null) org.setAllowSelfCheckIn(req.getAllowSelfCheckIn());
        if (req.getRequireWaiverForAccess() != null) org.setRequireWaiverForAccess(req.getRequireWaiverForAccess());
        if (req.getLateCancelHours() != null) org.setLateCancelHours(req.getLateCancelHours());

        org.setUpdatedAt(LocalDateTime.now());
        organizationRepository.save(org);

        auditService.record(org, actor, "SUBSCRIPTION_UPDATED", "ORGANIZATION", orgId,
                "Configuración / suscripción actualizada (" + prevTier.name() + " -> " + org.getSubscriptionTier().name() + ")",
                Map.of("previousTier", prevTier.name(), "subscriptionTier", org.getSubscriptionTier().name(),
                        "requireWaiverForAccess", Boolean.TRUE.equals(org.getRequireWaiverForAccess()),
                        "allowSelfCheckIn", !Boolean.FALSE.equals(org.getAllowSelfCheckIn())));

        long count = memberRepository.countByOrganizationId(orgId);
        long occ = checkInRepository.countActiveOccupancy(orgId, LocalDateTime.now().minusMinutes(OCCUPANCY_WINDOW_MINUTES));
        publishStaffEventAfterCommit(orgId, "SUBSCRIPTION_UPDATED",
                "Plan y configuración actualizados (" + org.effectiveSubscriptionTier().name() + ")",
                actor.getId(), orgId, occ, computeOccupancyPct(occ, org.getMaxCapacity()));
        return toSummaryDTO(org, owner, count, occ);
    }

    @Transactional
    public OrganizationSummaryDTO startTrial(User actor, Long orgId, StartTrialRequest req) {
        Organization org = organizationRepository.findByIdForUpdate(orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Organización no encontrada"));
        OrganizationMember owner = accessGuard.requireOwner(orgId, actor.getId());

        SubscriptionTier desired = req.getTrialTier();
        if (desired == SubscriptionTier.STARTER || desired.ordinal() <= org.getSubscriptionTier().ordinal()) {
            throw new BadRequestException("La prueba gratuita de 14 días aplica solo a un plan superior al actual.");
        }
        if (org.getTrialEndsAt() != null) {
            throw new BadRequestException("Esta organización ya ha utilizado su periodo de prueba gratuita.");
        }
        org.setTrialTier(desired);
        org.setTrialEndsAt(LocalDateTime.now().plusDays(TRIAL_DURATION_DAYS));
        org.setUpdatedAt(LocalDateTime.now());
        organizationRepository.save(org);

        auditService.record(org, actor, "TRIAL_STARTED", "ORGANIZATION", orgId,
                "Iniciada prueba gratuita de 14 días del plan " + desired.name(),
                Map.of("trialTier", desired.name()));

        long count = memberRepository.countByOrganizationId(orgId);
        long occ = checkInRepository.countActiveOccupancy(orgId, LocalDateTime.now().minusMinutes(OCCUPANCY_WINDOW_MINUTES));
        return toSummaryDTO(org, owner, count, occ);
    }

    @Transactional
    public QuoteRequestDTO createQuoteRequest(User actor, CreateQuoteRequest req) {
        Organization org = null;
        if (req.getOrganizationId() != null) {
            OrganizationMember admin = accessGuard.requireAdmin(req.getOrganizationId(), actor.getId());
            org = admin.getOrganization();
        }
        int locations = req.getLocationsCount() != null && req.getLocationsCount() > 0 ? req.getLocationsCount() : 1;
        int seats = req.getEstimatedSeats();
        double baseMonthly = req.getRequestedTier().getMonthlySaaSPriceEur() * locations;
        if (seats > req.getRequestedTier().getMaxMembers() * locations) {
            int extraBlocks = (int) Math.ceil((seats - req.getRequestedTier().getMaxMembers() * locations) / 250.0);
            baseMonthly += extraBlocks * 95.0;
        }
        double volumeDiscount = locations >= 10 ? 0.20 : (locations >= 3 ? 0.12 : 0.0);
        double monthlyEst = OrganizationAccessGuard.round1(baseMonthly * (1.0 - volumeDiscount));
        double annualEst = OrganizationAccessGuard.round1(monthlyEst * 10.0); // 2 months free on annual billing

        OrganizationQuoteRequest entity = OrganizationQuoteRequest.builder()
                .organization(org)
                .requestedBy(actor)
                .orgType(req.getOrgType())
                .requestedTier(req.getRequestedTier())
                .billingCycle(req.getBillingCycle() != null ? req.getBillingCycle().toUpperCase(Locale.ROOT) : "ANNUAL")
                .estimatedSeats(seats)
                .locationsCount(locations)
                .companyName(req.getCompanyName().trim())
                .contactName(req.getContactName().trim())
                .contactEmail(req.getContactEmail().trim())
                .estimatedMonthlyEur(monthlyEst)
                .estimatedAnnualEur(annualEst)
                .notes(OrganizationAccessGuard.trimOrNull(req.getNotes()))
                .status("NEW")
                .createdAt(LocalDateTime.now())
                .build();
        entity = quoteRequestRepository.save(entity);
        return toQuoteDTO(entity);
    }

    @Transactional(readOnly = true)
    public List<QuoteRequestDTO> listQuoteRequests(User actor, Long orgId) {
        accessGuard.requireAdmin(orgId, actor.getId());
        return quoteRequestRepository.findByOrganizationIdOrderByCreatedAtDesc(orgId).stream()
                .map(OrganizationService::toQuoteDTO)
                .toList();
    }

    @Transactional
    public OrganizationSummaryDTO uploadLogo(User actor, Long orgId, MultipartFile file) {
        Organization org = organizationRepository.findByIdForUpdate(orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Organización no encontrada"));
        OrganizationMember admin = accessGuard.requireAdmin(orgId, actor.getId());
        accessGuard.requireFeature(org, OrganizationFeature.CUSTOM_BRANDING);

        String previousLogo = org.getLogoUrl();
        String newLogoUrl = fileStorageService.storeFile(file, "org-logos");
        org.setLogoUrl(newLogoUrl);
        org.setUpdatedAt(LocalDateTime.now());
        organizationRepository.save(org);

        auditService.record(org, actor, "LOGO_UPDATED", "ORGANIZATION", orgId,
                "Logo corporativo del club actualizado", Map.of());

        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                @Override
                public void afterCommit() {
                    if (previousLogo != null) fileStorageService.deleteFile(previousLogo);
                }

                @Override
                public void afterCompletion(int status) {
                    if (status != STATUS_COMMITTED) fileStorageService.deleteFile(newLogoUrl);
                }
            });
        } else if (previousLogo != null) {
            fileStorageService.deleteFile(previousLogo);
        }

        long count = memberRepository.countByOrganizationId(orgId);
        long occ = checkInRepository.countActiveOccupancy(orgId, LocalDateTime.now().minusMinutes(OCCUPANCY_WINDOW_MINUTES));
        return toSummaryDTO(org, admin, count, occ);
    }

    @Transactional(readOnly = true)
    public List<OrganizationSummaryDTO> listSites(User actor, Long orgId) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        accessGuard.requireFeature(staff.getOrganization(), OrganizationFeature.MULTI_LOCATION);

        List<Organization> sites = organizationRepository.findByParentOrganizationIdOrderByCreatedAtAsc(orgId);
        if (sites.isEmpty()) return List.of();
        List<Long> siteIds = sites.stream().map(Organization::getId).toList();
        Map<Long, Long> memberCounts = batchMemberCounts(siteIds);
        Map<Long, Long> occCounts = batchOccupancyCounts(siteIds);
        Map<Long, OrganizationMember> myMemberships = memberRepository.findActiveByUserIdOrderByJoinedAtDesc(actor.getId())
                .stream().collect(Collectors.toMap(m -> m.getOrganization().getId(), m -> m, (a, b) -> a));

        return sites.stream()
                .map(s -> toSummaryDTO(s, myMemberships.get(s.getId()),
                        memberCounts.getOrDefault(s.getId(), 0L),
                        occCounts.getOrDefault(s.getId(), 0L)))
                .toList();
    }

    @Transactional
    public OrganizationSummaryDTO createSite(User actor, Long parentOrgId, CreateSiteRequest req) {
        Organization parent = organizationRepository.findByIdForUpdate(parentOrgId)
                .orElseThrow(() -> new ResourceNotFoundException("Organización matriz no encontrada"));
        accessGuard.requireOwner(parentOrgId, actor.getId());
        accessGuard.requireFeature(parent, OrganizationFeature.MULTI_LOCATION);

        if (parent.getParentOrganization() != null) {
            throw new BadRequestException("No se permiten sedes anidadas de tercer nivel; crea nuevas sedes desde la organización matriz.");
        }
        if (parent.getSubscriptionTier() != SubscriptionTier.ENTERPRISE) {
            throw new ForbiddenException("La creación de sedes adicionales requiere un plan ENTERPRISE de pago activo (no disponible en periodo de prueba).");
        }

        CreateOrganizationRequest childReq = new CreateOrganizationRequest();
        childReq.setName(req.getName().trim());
        childReq.setOrgType(OrganizationType.GYM);
        childReq.setSiteLabel(req.getSiteLabel().trim());
        childReq.setCity(req.getCity() != null ? req.getCity() : parent.getCity());
        childReq.setAddress(req.getAddress());
        childReq.setDescription(req.getDescription() != null ? req.getDescription() : parent.getDescription());
        childReq.setBrandColor(parent.getBrandColor());
        childReq.setSecondaryColor(parent.getSecondaryColor());
        childReq.setSubscriptionTier(parent.getSubscriptionTier());
        childReq.setMaxCapacity(req.getMaxCapacity() != null ? req.getMaxCapacity() : parent.getMaxCapacity());
        childReq.setMonthlyFeeEur(parent.getMonthlyFeeEur());
        childReq.setIsPublicDirectory(parent.getIsPublicDirectory());
        childReq.setRequireJoinApproval(parent.getRequireJoinApproval());

        OrganizationSummaryDTO created = createOrganizationInternal(
                parent.getOwner() != null ? parent.getOwner() : actor,
                childReq, Boolean.TRUE.equals(parent.getIsDemo()), parent, false);

        auditService.record(parent, actor, "SITE_CREATED", "ORGANIZATION", created.getId(),
                "Creada nueva sede \"" + created.getName() + "\" (" + created.getSiteLabel() + ")",
                Map.of("childOrgId", created.getId(), "siteLabel", created.getSiteLabel()));
        return created;
    }

    // ------------------------------------------------------------------ TV Wallboard (Zero Financial/Churn PII)

    @Transactional
    public WallboardDTO getWallboard(User actor, Long orgId) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.WALLBOARD);

        LocalDateTime now = LocalDateTime.now();
        LocalDateTime occupancySince = now.minusMinutes(OCCUPANCY_WINDOW_MINUTES);
        long liveOcc = checkInRepository.countActiveOccupancy(orgId, occupancySince);
        int occPct = computeOccupancyPct(liveOcc, org.getMaxCapacity());
        long checkInsToday = checkInRepository.countSince(orgId, LocalDate.now().atStartOfDay());

        // C-3: Strictly include canCheckIn() members in wallboard boss snapshot & leaderboards!
        List<Long> memberIds = memberRepository.findByOrganizationIdOrderByJoinedAtAsc(orgId).stream()
                .filter(m -> m.getMembershipStatus().canCheckIn())
                .map(m -> m.getUser().getId())
                .toList();

        LocalDateTime weekStart = LocalDate.now().with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY)).atStartOfDay();
        List<ClubLeaderboardEntryDTO> weeklyBoard = buildLeaderboard(orgId, actor.getId(), weekStart);
        boolean hasWeeklyActivity = weeklyBoard.stream()
                .anyMatch(e -> e.getWorkouts30d() > 0 || e.getCheckIns30d() > 0 || e.getVolume30d() > 0);
        String window = hasWeeklyActivity ? "WEEKLY" : "30D";
        List<ClubLeaderboardEntryDTO> board = (hasWeeklyActivity ? weeklyBoard : buildLeaderboard(orgId, actor.getId(), now.minusDays(30)))
                .stream().limit(10).toList();

        List<GymClassDTO> upcomingClasses = mapClasses(
                classRepository.findByOrganizationIdAndCancelledFalseAndStartTimeAfterOrderByStartTimeAsc(
                        orgId, now.minusMinutes(15)).stream().limit(6).toList(),
                actor.getId());

        List<ClubAnnouncementDTO> announcements = announcementService.listPublicWallboardAnnouncements(orgId, 5);

        BossFightService.ClubBossSnapshot boss = bossFightService.getClubBossSnapshot(memberIds);
        WallboardDTO.BossWallboardDTO bossDto = WallboardDTO.BossWallboardDTO.builder()
                .bossId(boss.bossId())
                .name(boss.bossName())
                .title(boss.bossTitle())
                .theme(boss.theme())
                .currentHp(boss.currentHp())
                .maxHp(boss.maxHp())
                .hpPercent(boss.hpPercent())
                .defeated(boss.defeated())
                .clubTotalDamage(boss.clubTotalDamage())
                .recentClubHits(boss.recentClubHits())
                .build();

        return WallboardDTO.builder()
                .organizationId(orgId)
                .name(org.getName())
                .orgType(org.getOrgType())
                .tagline(org.getTagline())
                .logoUrl(org.getLogoUrl())
                .brandColor(org.getBrandColor())
                .secondaryColor(org.getSecondaryColor())
                .joinQrPayload("CGJOIN:" + org.getInviteCode())
                .liveOccupancy(liveOcc)
                .maxCapacity(org.getMaxCapacity())
                .occupancyPercent(occPct)
                .checkInsToday(checkInsToday)
                .leaderboardWindow(window)
                .leaderboard(board)
                .upcomingClasses(upcomingClasses)
                .announcements(announcements)
                .bossFight(bossDto)
                .generatedAt(now)
                .build();
    }

    // ------------------------------------------------------------------ Leave & Clean Dismantle

    @Transactional
    public void leaveOrganization(User user, Long orgId) {
        Organization org = organizationRepository.findByIdForUpdate(orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Organización no encontrada"));
        OrganizationMember member = accessGuard.requireMember(orgId, user.getId());
        long totalMembers = memberRepository.countByOrganizationId(orgId);

        if (member.getRole() == OrganizationRole.OWNER) {
            boolean isDemo = Boolean.TRUE.equals(org.getIsDemo());
            if (!isDemo && totalMembers > 1) {
                throw new BadRequestException("Como propietario principal, no puedes abandonar el club mientras haya otros miembros activos.");
            }
            String logoToDelete = org.getLogoUrl();
            // Cleanly dismantle ALL V11 & legacy org-scoped child records in FK-safe order (zero FK errors!)
            ptCreditTransactionRepository.deleteByOrganizationId(orgId);
            ptSessionPackRepository.deleteByOrganizationId(orgId);
            retentionInterventionRepository.deleteByOrganizationId(orgId);
            retentionPlaybookRepository.deleteByOrganizationId(orgId);
            waiverAcceptanceRepository.deleteByOrganizationId(orgId);
            waiverTemplateRepository.deleteByOrganizationId(orgId);
            announcementReadRepository.deleteByOrganizationId(orgId);
            auditLogRepository.deleteByOrganizationId(orgId);
            bookingRepository.deleteByOrganizationId(orgId);
            classRepository.deleteByOrganizationId(orgId);
            announcementRepository.deleteByOrganizationId(orgId);
            checkInRepository.deleteByOrganizationId(orgId);
            coachingNoteRepository.deleteByOrganizationId(orgId);
            coachingNudgeRepository.deleteByOrganizationId(orgId);
            challengeParticipantRepository.deleteByOrganizationId(orgId);
            challengeRepository.deleteByOrganizationId(orgId);
            quoteRequestRepository.clearOrganizationId(orgId);
            trainingProgramRepository.clearOrganizationId(orgId);
            routineRepository.clearOrganizationTemplates(orgId);
            routineRepository.clearAssignedByOrg(orgId);
            organizationRepository.clearParentOrganization(orgId);
            memberRepository.deleteByOrganizationId(orgId);
            organizationRepository.deleteByIdDirect(orgId);

            if (logoToDelete != null && !logoToDelete.isBlank()) {
                if (TransactionSynchronizationManager.isSynchronizationActive()) {
                    TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                        @Override
                        public void afterCommit() {
                            fileStorageService.deleteFile(logoToDelete);
                        }
                    });
                } else {
                    fileStorageService.deleteFile(logoToDelete);
                }
            }
            return;
        }

        // Cancel only future active bookings (with pessimistic class lock & eligible waitlist promotion)
        boolean wasStaff = member.getRole().canManageOperations();
        boolean wasTrial = member.getMembershipStatus() == MembershipStatus.TRIAL;
        cancelFutureBookingsForMember(orgId, user.getId());
        checkInRepository.closeAllOpenCheckIns(orgId, user.getId(), LocalDateTime.now());
        challengeParticipantRepository.deleteByOrganizationIdAndUserId(orgId, user.getId());

        // C-4 & H-2: Preserve LEFT row (with sentinel if EXPIRED/PAUSED), revoke wellness consent, rotate passToken, wipe coach targets!
        boolean wasSuspended = member.getMembershipStatus().isBlockedFromSelfRejoin();
        member.setRole(OrganizationRole.MEMBER);
        member.setAssignedCoach(null);
        member.setMembershipStatus(MembershipStatus.LEFT);
        member.setShareWellnessAggregate(false);
        member.setShareWellnessWithCoach(false);
        member.setPassToken(generateToken(16));
        clearMemberCoachTargets(member);
        if (wasTrial && (member.getPlanName() == null || !member.getPlanName().toLowerCase(Locale.ROOT).contains("prueba"))) {
            member.setPlanName("Prueba");
        }
        if (wasSuspended) {
            member.setRenewalDate(SUSPENDED_SENTINEL_DATE);
        }
        memberRepository.saveAndFlush(member);
        if (wasStaff) {
            memberRepository.clearAssignedCoach(orgId, user.getId());
        }
    }

    private void cancelFutureBookingsForMember(Long orgId, Long userId) {
        LocalDateTime now = LocalDateTime.now();
        // Acquire GymClass locks strictly in gymClass.id ASC order to prevent AB-BA deadlocks on concurrent leaves
        List<Long> futureClassIds = bookingRepository.findByOrganizationIdAndUserId(orgId, userId).stream()
                .filter(b -> b.getStatus() == BookingStatus.CONFIRMED || b.getStatus() == BookingStatus.WAITLISTED)
                .filter(b -> !b.getGymClass().getStartTime().isBefore(now))
                .map(b -> b.getGymClass().getId())
                .distinct()
                .sorted()
                .toList();
        for (Long classId : futureClassIds) {
            GymClass lockedClass = classRepository.findByIdAndOrganizationIdForUpdate(classId, orgId).orElse(null);
            if (lockedClass == null) continue;
            // Re-fetch booking AFTER acquiring GymClass FOR UPDATE so we never overwrite a concurrent ATTENDED/NO_SHOW!
            GymClassBooking freshBooking = bookingRepository.findByGymClassIdAndUserId(classId, userId).orElse(null);
            if (freshBooking == null
                    || (freshBooking.getStatus() != BookingStatus.CONFIRMED
                    && freshBooking.getStatus() != BookingStatus.WAITLISTED)) {
                continue;
            }
            freshBooking.setStatus(BookingStatus.CANCELLED);
            bookingRepository.saveAndFlush(freshBooking);
            promoteNextEligibleWaitlist(orgId, lockedClass);
        }
    }

    // ------------------------------------------------------------------ Helpers

    private void seedWelcomeAnnouncement(Organization org, User owner, LocalDateTime now) {
        boolean corp = org.getOrgType() == OrganizationType.CORPORATE;
        String title = corp
                ? "¡Bienvenidos al Programa de Bienestar Corporativo!"
                : OrganizationAccessGuard.clamp("¡Bienvenidos a " + org.getName() + " en CarviGym!", 120);
        announcementRepository.save(ClubAnnouncement.builder()
                .organization(org)
                .author(owner)
                .title(title)
                .content("Usa tu Pase QR digital para fichar entrada, reserva tus clases en 1 toque y sube al ranking interno con series verificadas por Spotter IA.")
                .category(corp ? "WELLNESS" : "GENERAL")
                .pinned(true)
                .createdAt(now)
                .build());
    }

    private void seedOptInStarterClasses(Organization org, User owner, LocalDateTime now) {
        LocalDateTime nextHour = now.plusHours(2).withMinute(0).withSecond(0).withNano(0);
        boolean corp = org.getOrgType() == OrganizationType.CORPORATE;
        classRepository.saveAll(List.of(
                GymClass.builder()
                        .organization(org)
                        .title(corp ? "Pausa Activa & Movilidad Cervical" : "Fuerza & Técnica con Spotter IA")
                        .description(corp
                                ? "Sesión express para liberar espalda, hombros y energía entre reuniones."
                                : "Aprende sentadilla y press perfecto con análisis biomecánico en vivo.")
                        .category(corp ? "WELLNESS" : "STRENGTH")
                        .coachName(OrganizationAccessGuard.displayName(owner))
                        .coachUser(owner)
                        .room(corp ? "Sala Wellness / Online" : "Zona Rack 1")
                        .startTime(nextHour)
                        .durationMinutes(corp ? 35 : 55)
                        .capacity(corp ? 30 : 14)
                        .createdBy(owner)
                        .createdAt(now)
                        .build()
        ));
    }

    private OrganizationMemberDTO buildSingleMemberDTO(Organization org, OrganizationMember m, boolean canSeeFinancials) {
        Long orgId = org.getId();
        Long uid = m.getUser().getId();
        LocalDateTime now = LocalDateTime.now();
        LocalDateTime thirtyDaysAgo = now.minusDays(30);
        boolean hasChurnRadar = org.effectiveSubscriptionTier().includes(OrganizationFeature.CHURN_RADAR);

        WorkoutStats ws = loadWorkoutStats(List.of(uid), thirtyDaysAgo).getOrDefault(uid, WorkoutStats.EMPTY);
        LocalDateTime lastW = loadLastWorkoutMap(List.of(uid)).get(uid);
        List<Object[]> ciRows = checkInRepository.summarizeSingleUserSince(orgId, uid, thirtyDaysAgo);
        CheckInStats cs = ciRows.isEmpty() ? CheckInStats.EMPTY
                : new CheckInStats(((Number) ciRows.get(0)[2]).longValue(), (LocalDateTime) ciRows.get(0)[1]);
        LocalDateTime lastCiEver = checkInRepository.findLastCheckInEver(orgId, uid);
        List<GymCheckIn> recentOpen = checkInRepository.findRecentOpenCheckIns(
                orgId, uid, now.minusMinutes(OCCUPANCY_WINDOW_MINUTES));
        LocalDateTime checkedInSince = recentOpen.isEmpty() ? null : recentOpen.get(0).getCheckedInAt();
        Integer avgForm = loadAvgFormScores(List.of(uid), thirtyDaysAgo).get(uid);
        int streak = streakService.getStreak(uid).getCurrentStreak();

        LocalDateTime lastAct = latestOf(ws.lastFinishedAt, cs.lastCheckInAt, lastW, lastCiEver);
        int daysInactive = lastAct != null
                ? (int) Math.max(0, Duration.between(lastAct, now).toDays())
                : (int) Math.max(0, Duration.between(m.getJoinedAt(), now).toDays());
        ChurnEvaluation churn = evaluateChurnRisk(m, daysInactive, ws.sessions + cs.checkIns, now);

        return buildMemberDTO(m, canSeeFinancials, hasChurnRadar, lastAct, ws.sessions, cs.checkIns,
                avgForm, streak, daysInactive, churn, checkedInSince);
    }

    private ChurnEvaluation evaluateSingleMemberChurn(Long orgId, OrganizationMember m, LocalDateTime now) {
        Long uid = m.getUser().getId();
        LocalDateTime thirtyDaysAgo = now.minusDays(30);
        WorkoutStats ws = loadWorkoutStats(List.of(uid), thirtyDaysAgo).getOrDefault(uid, WorkoutStats.EMPTY);
        LocalDateTime lastW = loadLastWorkoutMap(List.of(uid)).get(uid);
        List<Object[]> ciRows = checkInRepository.summarizeSingleUserSince(orgId, uid, thirtyDaysAgo);
        CheckInStats cs = ciRows.isEmpty() ? CheckInStats.EMPTY
                : new CheckInStats(((Number) ciRows.get(0)[2]).longValue(), (LocalDateTime) ciRows.get(0)[1]);
        LocalDateTime lastCiEver = checkInRepository.findLastCheckInEver(orgId, uid);
        LocalDateTime lastAct = latestOf(ws.lastFinishedAt, cs.lastCheckInAt, lastW, lastCiEver);
        int daysInactive = lastAct != null
                ? (int) Math.max(0, Duration.between(lastAct, now).toDays())
                : (int) Math.max(0, Duration.between(m.getJoinedAt(), now).toDays());
        return evaluateChurnRisk(m, daysInactive, ws.sessions + cs.checkIns, now);
    }

    private static OrganizationMemberDTO buildMemberDTO(OrganizationMember m, boolean canSeeFinancials,
                                                        boolean includeChurn,
                                                        LocalDateTime lastActivity, long sessions30d, long checkIns30d,
                                                        Integer avgForm, int streak, int daysInactive,
                                                        ChurnEvaluation churn, LocalDateTime checkedInSince) {
        return OrganizationMemberDTO.builder()
                .userId(m.getUser().getId())
                .username(m.getUser().getUsername())
                .displayName(OrganizationAccessGuard.displayName(m.getUser()))
                .profileImageUrl(m.getUser().getProfileImageUrl())
                .role(m.getRole())
                .membershipStatus(m.getMembershipStatus())
                .planName(m.getPlanName())
                .monthlyPriceEur(canSeeFinancials ? m.getMonthlyPriceEur() : null)
                .department(m.getDepartment())
                .renewalDate(m.getRenewalDate())
                .joinedAt(m.getJoinedAt())
                .lastActivityAt(lastActivity)
                .lastOutreachAt(m.getLastOutreachAt())
                .lastCoachCheckinAt(m.getLastCoachCheckinAt())
                .sessionsLast30Days(sessions30d)
                .checkInsLast30Days(checkIns30d)
                .avgFormScore(avgForm)
                .currentStreak(streak)
                .daysInactive(daysInactive)
                .churnRiskScore(includeChurn ? churn.score : null)
                .churnRiskLevel(includeChurn ? churn.level : null)
                .churnReason(includeChurn ? churn.reason : null)
                .assignedCoachUserId(m.getAssignedCoach() != null ? m.getAssignedCoach().getId() : null)
                .assignedCoachName(m.getAssignedCoach() != null ? OrganizationAccessGuard.displayName(m.getAssignedCoach()) : null)
                .coachSpecialty(m.getCoachSpecialty())
                .coachingCapacity(m.getCoachingCapacity())
                .targetWorkoutsPerWeek(m.getTargetWorkoutsPerWeek())
                // C-1: Strip HR aggregate consent flag from staff member lists so individual HR opt-in cannot be enumerated!
                .shareWellnessAggregate(null)
                .shareWellnessWithCoach(Boolean.TRUE.equals(m.getShareWellnessWithCoach()))
                .currentlyInside(checkedInSince != null)
                .checkedInSince(checkedInSince)
                .parqClearanceStatus(m.getParqClearanceStatus())
                .ptCreditsRemaining(m.getPtCreditsRemaining())
                .build();
    }

    private List<GymClassDTO> mapClasses(List<GymClass> classes, Long currentUserId) {
        if (classes.isEmpty()) return List.of();
        List<Long> ids = classes.stream().map(GymClass::getId).toList();
        List<GymClassBooking> bookings = bookingRepository.findByGymClassIdInAndStatusIn(
                ids, List.of(BookingStatus.CONFIRMED, BookingStatus.WAITLISTED, BookingStatus.ATTENDED, BookingStatus.NO_SHOW));

        Map<Long, Long> confirmedCounts = new HashMap<>();
        Map<Long, Long> waitlistCounts = new HashMap<>();
        Map<Long, BookingStatus> myStatus = new HashMap<>();
        for (GymClassBooking b : bookings) {
            Long cid = b.getGymClass().getId();
            if (b.getStatus() == BookingStatus.CONFIRMED
                    || b.getStatus() == BookingStatus.ATTENDED
                    || b.getStatus() == BookingStatus.NO_SHOW) {
                confirmedCounts.merge(cid, 1L, Long::sum);
            } else if (b.getStatus() == BookingStatus.WAITLISTED) {
                waitlistCounts.merge(cid, 1L, Long::sum);
            }
            if (b.getUser().getId().equals(currentUserId)) {
                myStatus.put(cid, b.getStatus());
            }
        }

        return classes.stream().map(c -> {
            long conf = confirmedCounts.getOrDefault(c.getId(), 0L);
            long wait = waitlistCounts.getOrDefault(c.getId(), 0L);
            return GymClassDTO.builder()
                    .id(c.getId())
                    .title(c.getTitle())
                    .description(c.getDescription())
                    .category(c.getCategory())
                    .coachName(c.getCoachName())
                    .coachUserId(c.getCoachUser() != null ? c.getCoachUser().getId() : null)
                    .room(c.getRoom())
                    .startTime(c.getStartTime())
                    .durationMinutes(c.getDurationMinutes())
                    .capacity(c.getCapacity())
                    .confirmedCount(conf)
                    .waitlistCount(wait)
                    .myBookingStatus(myStatus.get(c.getId()))
                    .full(conf >= c.getCapacity())
                    .recurrenceGroupId(c.getRecurrenceGroupId())
                    .build();
        }).toList();
    }

    private List<ClubLeaderboardEntryDTO> buildLeaderboard(Long orgId, Long currentUserId, LocalDateTime since) {
        // C-3: Strictly filter leaderboard to active/trial (canCheckIn()) members!
        List<OrganizationMember> members = memberRepository.findByOrganizationIdOrderByJoinedAtAsc(orgId).stream()
                .filter(m -> m.getMembershipStatus().canCheckIn())
                .toList();
        if (members.isEmpty()) return List.of();
        List<Long> userIds = members.stream().map(m -> m.getUser().getId()).toList();
        Map<Long, WorkoutStats> wsMap = loadWorkoutStats(userIds, since);
        Map<Long, CheckInStats> csMap = loadCheckInStats(orgId, since);
        Map<Long, Integer> formMap = loadAvgFormScores(userIds, since);

        List<ClubLeaderboardEntryDTO> rows = new ArrayList<>();
        for (OrganizationMember m : members) {
            Long uid = m.getUser().getId();
            WorkoutStats ws = wsMap.getOrDefault(uid, WorkoutStats.EMPTY);
            CheckInStats cs = csMap.getOrDefault(uid, CheckInStats.EMPTY);
            rows.add(ClubLeaderboardEntryDTO.builder()
                    .userId(uid)
                    .username(m.getUser().getUsername())
                    .displayName(OrganizationAccessGuard.displayName(m.getUser()))
                    .profileImageUrl(m.getUser().getProfileImageUrl())
                    .department(m.getDepartment())
                    .workouts30d(ws.sessions)
                    .checkIns30d(cs.checkIns)
                    .volume30d(OrganizationAccessGuard.round1(ws.volume))
                    .avgFormScore(formMap.get(uid))
                    .me(uid.equals(currentUserId))
                    .build());
        }
        rows.sort(Comparator.comparingDouble((ClubLeaderboardEntryDTO e) ->
                        e.getWorkouts30d() * 500.0 + e.getCheckIns30d() * 250.0 + e.getVolume30d())
                .reversed());
        for (int i = 0; i < rows.size(); i++) {
            rows.get(i).setPosition(i + 1);
        }
        return rows.stream().limit(25).toList();
    }

    private List<B2bDashboardDTO.DepartmentStatDTO> buildDepartmentStats(List<OrganizationMemberDTO> members) {
        Map<String, List<OrganizationMemberDTO>> grouped = new LinkedHashMap<>();
        for (OrganizationMemberDTO m : members) {
            if (m.getDepartment() != null && !m.getDepartment().isBlank()) {
                grouped.computeIfAbsent(m.getDepartment(), k -> new ArrayList<>()).add(m);
            }
        }
        return grouped.entrySet().stream().map(e -> {
            List<OrganizationMemberDTO> list = e.getValue();
            long active = list.stream()
                    .filter(m -> m.getDaysInactive() <= 14 && (m.getSessionsLast30Days() > 0 || m.getCheckInsLast30Days() > 0))
                    .count();
            long workouts = list.stream().mapToLong(OrganizationMemberDTO::getSessionsLast30Days).sum();
            return B2bDashboardDTO.DepartmentStatDTO.builder()
                    .department(e.getKey())
                    .members(list.size())
                    .activeMembers(active)
                    .totalWorkouts30d(workouts)
                    .participationPct(list.isEmpty() ? 0.0 : OrganizationAccessGuard.round1((active * 100.0) / list.size()))
                    .build();
        }).sorted(Comparator.comparingDouble(B2bDashboardDTO.DepartmentStatDTO::getParticipationPct).reversed()).toList();
    }

    /** Covers ALL 24 hours (0..23) in 7 non-overlapping buckets so zero check-ins are ever dropped. */
    private List<B2bDashboardDTO.PeakHourDTO> buildPeakHours(Long orgId, LocalDateTime since) {
        long[] buckets = new long[7];
        for (GymCheckIn c : checkInRepository.findSince(orgId, since)) {
            int h = c.getCheckedInAt().getHour();
            if (h <= 8) buckets[0]++;
            else if (h <= 11) buckets[1]++;
            else if (h <= 13) buckets[2]++;
            else if (h <= 16) buckets[3]++;
            else if (h <= 18) buckets[4]++;
            else if (h <= 20) buckets[5]++;
            else buckets[6]++;
        }
        int[] bucketHours = {7, 9, 12, 14, 17, 19, 21};
        String[] labels = {"00-08h", "09-11h", "12-13h", "14-16h", "17-18h", "19-20h", "21-23h"};
        List<B2bDashboardDTO.PeakHourDTO> out = new ArrayList<>(7);
        for (int i = 0; i < 7; i++) {
            out.add(B2bDashboardDTO.PeakHourDTO.builder()
                    .hour(bucketHours[i])
                    .label(labels[i])
                    .checkIns(buckets[i])
                    .build());
        }
        return out;
    }

    private record WorkoutStats(long sessions, double volume, LocalDateTime lastFinishedAt) {
        static final WorkoutStats EMPTY = new WorkoutStats(0, 0.0, null);
    }

    private record CheckInStats(long checkIns, LocalDateTime lastCheckInAt) {
        static final CheckInStats EMPTY = new CheckInStats(0, null);
    }

    public record ChurnEvaluation(int score, String level, String reason) {}

    public static ChurnEvaluation evaluateChurnRisk(OrganizationMember m, int daysInactive, long activity30d, LocalDateTime now) {
        if (m.getRole().canManageOperations()) {
            return new ChurnEvaluation(0, "STAFF", "Personal del club");
        }
        if (m.getMembershipStatus() == MembershipStatus.EXPIRED) {
            return new ChurnEvaluation(95, "CRITICAL", "Cuota vencida · Requiere renovación inmediata");
        }
        if (m.getMembershipStatus() == MembershipStatus.PENDING) {
            return new ChurnEvaluation(0, "PENDING", "Pendiente de aprobación de alta");
        }
        if (m.getMembershipStatus() == MembershipStatus.PAUSED) {
            return new ChurnEvaluation(60, "MEDIUM", "Membresía pausada · Programar seguimiento de retorno");
        }
        // 7-day new-member onboarding grace period
        long daysSinceJoined = m.getJoinedAt() != null ? Math.max(0, Duration.between(m.getJoinedAt(), now).toDays()) : 99;
        if (daysSinceJoined < 7) {
            return new ChurnEvaluation(15, "LOW", "Socio recién incorporado (periodo de bienvenida)");
        }
        if (daysInactive >= 21) {
            return new ChurnEvaluation(88, "CRITICAL", "Lleva " + daysInactive + " días sin entrenar ni fichar");
        }
        if (daysInactive >= 12) {
            return new ChurnEvaluation(72, "HIGH", "Inactivo hace " + daysInactive + " días · Alto riesgo de baja");
        }
        if (daysInactive >= 7 || activity30d <= 2) {
            return new ChurnEvaluation(52, "MEDIUM", activity30d <= 2
                    ? "Baja frecuencia (" + activity30d + " visitas en 30d)"
                    : "Lleva " + daysInactive + " días sin visitar el club");
        }
        return new ChurnEvaluation(12, "LOW", "Activo y fidelizado (" + activity30d + " sesiones/visitas 30d)");
    }

    private Map<Long, Long> batchMemberCounts(List<Long> orgIds) {
        if (orgIds.isEmpty()) return Map.of();
        Map<Long, Long> map = new HashMap<>();
        for (Object[] row : memberRepository.countActiveMembersByOrgIds(orgIds)) {
            map.put(((Number) row[0]).longValue(), ((Number) row[1]).longValue());
        }
        return map;
    }

    private Map<Long, Long> batchOccupancyCounts(List<Long> orgIds) {
        if (orgIds.isEmpty()) return Map.of();
        Map<Long, Long> map = new HashMap<>();
        LocalDateTime since = LocalDateTime.now().minusMinutes(OCCUPANCY_WINDOW_MINUTES);
        for (Object[] row : checkInRepository.countActiveOccupancyByOrgIds(orgIds, since)) {
            map.put(((Number) row[0]).longValue(), ((Number) row[1]).longValue());
        }
        return map;
    }

    private Map<Long, WorkoutStats> loadWorkoutStats(List<Long> userIds, LocalDateTime since) {
        if (userIds.isEmpty()) return Map.of();
        Map<Long, WorkoutStats> map = new HashMap<>();
        for (Object[] row : workoutRepository.summarizeFinishedByUsersSince(userIds, since)) {
            Long uid = ((Number) row[0]).longValue();
            long count = ((Number) row[1]).longValue();
            double vol = row[2] != null ? ((Number) row[2]).doubleValue() : 0.0;
            LocalDateTime last = (LocalDateTime) row[3];
            map.put(uid, new WorkoutStats(count, vol, last));
        }
        return map;
    }

    private Map<Long, LocalDateTime> loadLastWorkoutMap(List<Long> userIds) {
        if (userIds.isEmpty()) return Map.of();
        Map<Long, LocalDateTime> map = new HashMap<>();
        for (Object[] row : workoutRepository.findLastFinishedByUsers(userIds)) {
            map.put(((Number) row[0]).longValue(), (LocalDateTime) row[1]);
        }
        return map;
    }

    private Map<Long, CheckInStats> loadCheckInStats(Long orgId, LocalDateTime since) {
        Map<Long, CheckInStats> map = new HashMap<>();
        for (Object[] row : checkInRepository.summarizeByUserSince(orgId, since)) {
            Long uid = ((Number) row[0]).longValue();
            LocalDateTime last = (LocalDateTime) row[1];
            long count = ((Number) row[2]).longValue();
            map.put(uid, new CheckInStats(count, last));
        }
        return map;
    }

    private Map<Long, LocalDateTime> loadLastCheckInEverMap(Long orgId) {
        Map<Long, LocalDateTime> map = new HashMap<>();
        for (Object[] row : checkInRepository.findLastCheckInEverByOrg(orgId)) {
            map.put(((Number) row[0]).longValue(), (LocalDateTime) row[1]);
        }
        return map;
    }

    private Map<Long, LocalDateTime> loadActiveOpenCheckInsMap(Long orgId, LocalDateTime since) {
        Map<Long, LocalDateTime> map = new HashMap<>();
        for (Object[] row : checkInRepository.findActiveOpenCheckInsByOrg(orgId, since)) {
            map.put(((Number) row[0]).longValue(), (LocalDateTime) row[1]);
        }
        return map;
    }

    private static void clearMemberCoachTargets(OrganizationMember member) {
        member.setTargetWorkoutsPerWeek(null);
        member.setTargetWeightKg(null);
        member.setTargetCalories(null);
        member.setTargetProteinG(null);
        member.setBodyGoalSummary(null);
        member.setGoalTargetDate(null);
    }

    private Map<Long, Integer> loadAvgFormScores(List<Long> userIds, LocalDateTime since) {
        if (userIds.isEmpty()) return Map.of();
        Map<Long, Integer> map = new HashMap<>();
        for (Object[] row : workoutSetRepository.summarizeFormScoresByUsersSince(userIds, since)) {
            if (row[1] != null) {
                map.put(((Number) row[0]).longValue(), (int) Math.round(((Number) row[1]).doubleValue()));
            }
        }
        return map;
    }

    /** P0-5: Broadcasts named check-in/out/attendance/billing events strictly to /topic/org/{orgId}/staff. */
    private void publishStaffEventAfterCommit(Long orgId, String eventType, String summary,
                                              Long actorUserId, Long targetId,
                                              Long liveOccupancy, Integer occupancyPercent) {
        OrgLiveEventDTO event = OrgLiveEventDTO.builder()
                .organizationId(orgId)
                .eventType(eventType)
                .summary(summary)
                .actorUserId(actorUserId)
                .targetId(targetId)
                .liveOccupancy(liveOccupancy)
                .occupancyPercent(occupancyPercent)
                .occurredAt(LocalDateTime.now())
                .build();
        sendAfterCommit("/topic/org/" + orgId + "/staff", event);
    }

    /** P0-5: Broadcasts anonymous occupancy/schedule/announcement updates to /topic/org/{orgId}/public (zero member PII!). */
    private void publishPublicEventAfterCommit(Long orgId, String eventType, String summary,
                                               Long targetId, Long liveOccupancy, Integer occupancyPercent) {
        OrgLiveEventDTO event = OrgLiveEventDTO.builder()
                .organizationId(orgId)
                .eventType(eventType)
                .summary(summary)
                .actorUserId(null)
                .targetId(targetId)
                .liveOccupancy(liveOccupancy)
                .occupancyPercent(occupancyPercent)
                .occurredAt(LocalDateTime.now())
                .build();
        sendAfterCommit("/topic/org/" + orgId + "/public", event);
    }

    private void sendAfterCommit(String destination, OrgLiveEventDTO event) {
        Runnable send = () -> messagingTemplate.convertAndSend(destination, event);
        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                @Override
                public void afterCommit() {
                    send.run();
                }
            });
        } else {
            send.run();
        }
    }

    private static OrganizationSummaryDTO toSummaryDTO(Organization org, OrganizationMember myMember,
                                                       long memberCount, long occupancy) {
        boolean isStaff = myMember != null && myMember.getRole().canManageOperations()
                && myMember.getMembershipStatus().isStaffOperational();
        boolean isAdmin = myMember != null && myMember.getRole().canManageBillingAndSettings()
                && myMember.getMembershipStatus().isStaffOperational();
        // C-3: Issue myPassToken/myQrPayload ONLY when canCheckIn(), and encode org.getId() (NEVER inviteCode!)
        boolean canCheckIn = myMember != null && myMember.getMembershipStatus().canCheckIn();
        String passToken = canCheckIn ? myMember.getPassToken() : null;
        String qrPayload = canCheckIn ? ("CGPASS:" + org.getId() + ":" + myMember.getPassToken()) : null;
        SubscriptionTier effective = org.effectiveSubscriptionTier();
        return OrganizationSummaryDTO.builder()
                .id(org.getId())
                .name(org.getName())
                .slug(org.getSlug())
                .orgType(org.getOrgType())
                // Keep private inviteCode visible ONLY to active staff (public directory joins via /join-public)
                .inviteCode(isStaff ? org.getInviteCode() : null)
                .tagline(org.getTagline())
                .description(org.getDescription())
                .city(org.getCity())
                .address(org.getAddress())
                .logoUrl(org.getLogoUrl())
                .brandColor(org.getBrandColor())
                .secondaryColor(org.getSecondaryColor())
                .subscriptionTier(org.getSubscriptionTier())
                .effectiveSubscriptionTier(effective)
                .billingCycle(org.getBillingCycle())
                .billingEmail(isAdmin ? org.getBillingEmail() : null)
                .trialTier(org.getTrialTier())
                .trialEndsAt(org.getTrialEndsAt())
                .isDemo(Boolean.TRUE.equals(org.getIsDemo()))
                .parentOrganizationId(org.getParentOrganization() != null ? org.getParentOrganization().getId() : null)
                .siteLabel(org.getSiteLabel())
                .defaultDepartments(org.getDefaultDepartments())
                .isPublicDirectory(Boolean.TRUE.equals(org.getIsPublicDirectory()))
                .requireJoinApproval(Boolean.TRUE.equals(org.getRequireJoinApproval()))
                .allowSelfCheckIn(!Boolean.FALSE.equals(org.getAllowSelfCheckIn()))
                .requireWaiverForAccess(Boolean.TRUE.equals(org.getRequireWaiverForAccess()))
                .lateCancelHours(org.getLateCancelHours() != null ? org.getLateCancelHours() : 0)
                .maxMembers(effective.getMaxMembers())
                .maxStaffSeats(effective.getMaxStaffSeats())
                .maxCapacity(org.getMaxCapacity())
                .monthlyFeeEur(org.getMonthlyFeeEur())
                .memberCount(memberCount)
                .currentOccupancy(occupancy)
                .myRole(myMember != null ? myMember.getRole() : null)
                .myMembershipStatus(myMember != null ? myMember.getMembershipStatus() : null)
                .myPlanName(myMember != null ? myMember.getPlanName() : null)
                .myDepartment(myMember != null ? myMember.getDepartment() : null)
                .myShareWellnessAggregate(myMember != null ? Boolean.TRUE.equals(myMember.getShareWellnessAggregate()) : null)
                .myShareWellnessWithCoach(myMember != null ? Boolean.TRUE.equals(myMember.getShareWellnessWithCoach()) : null)
                .myParqClearanceStatus(myMember != null ? myMember.getParqClearanceStatus() : null)
                .myPtCreditsRemaining(myMember != null ? myMember.getPtCreditsRemaining() : null)
                .myPassToken(passToken)
                .myQrPayload(qrPayload)
                .includedFeatures(effective.includedFeatures().stream().map(Enum::name).toList())
                .build();
    }

    private static ClubAnnouncementDTO toAnnouncementDTO(ClubAnnouncement a) {
        return ClubAnnouncementDTO.builder()
                .id(a.getId())
                .title(a.getTitle())
                .content(a.getContent())
                .category(a.getCategory())
                .pinned(Boolean.TRUE.equals(a.getPinned()))
                .authorName(OrganizationAccessGuard.displayName(a.getAuthor()))
                .createdAt(a.getCreatedAt())
                .build();
    }

    private static QuoteRequestDTO toQuoteDTO(OrganizationQuoteRequest q) {
        return QuoteRequestDTO.builder()
                .id(q.getId())
                .organizationId(q.getOrganization() != null ? q.getOrganization().getId() : null)
                .orgType(q.getOrgType())
                .requestedTier(q.getRequestedTier())
                .billingCycle(q.getBillingCycle())
                .estimatedSeats(q.getEstimatedSeats())
                .locationsCount(q.getLocationsCount())
                .companyName(q.getCompanyName())
                .contactName(q.getContactName())
                .contactEmail(q.getContactEmail())
                .estimatedMonthlyEur(q.getEstimatedMonthlyEur())
                .estimatedAnnualEur(q.getEstimatedAnnualEur())
                .notes(q.getNotes())
                .status(q.getStatus())
                .createdAt(q.getCreatedAt())
                .build();
    }

    /** Handles raw tokens as well as CGPASS:<code:token> even under Spanish HID QR scanners (: -> ñ/Ñ/;). */
    public static String extractPassToken(String raw) {
        String cleaned = raw == null ? "" : raw.trim();
        String upper = cleaned.toUpperCase(Locale.ROOT);
        if (upper.startsWith("CGPASS")) {
            String[] parts = cleaned.split("[:;ñÑ]+");
            if (parts.length >= 3) {
                return parts[parts.length - 1].trim().toUpperCase(Locale.ROOT);
            }
        }
        return upper;
    }

    private static String sanitizeStaffMethod(String requested, String fallback) {
        if (requested == null || requested.isBlank()) return fallback;
        String upper = requested.trim().toUpperCase(Locale.ROOT);
        return ALLOWED_STAFF_CHECKIN_METHODS.contains(upper) ? upper : fallback;
    }

    private static int computeOccupancyPct(long occupancy, Integer maxCapacity) {
        return maxCapacity != null && maxCapacity > 0
                ? (int) Math.min(100, Math.round((occupancy * 100.0) / maxCapacity))
                : 0;
    }

    private String uniqueSlug(String name, boolean forceRandomSuffix) {
        String base = Normalizer.normalize(name, Normalizer.Form.NFD)
                .replaceAll("\\p{M}", "")
                .toLowerCase(Locale.ROOT)
                .replaceAll("[^a-z0-9]+", "-")
                .replaceAll("(^-|-$)", "");
        if (base.isEmpty()) base = "club";
        if (base.length() > 60) base = base.substring(0, 60);
        if (!forceRandomSuffix && !organizationRepository.existsBySlug(base)) {
            return base;
        }
        for (int i = 0; i < 20; i++) {
            String candidate = base + "-" + generateToken(5).toLowerCase(Locale.ROOT);
            if (!organizationRepository.existsBySlug(candidate)) {
                return candidate;
            }
        }
        return base + "-" + UUID.randomUUID().toString().substring(0, 8);
    }

    private String uniqueInviteCode(String prefix) {
        // C-3: 8 chars of 32-char alphabet = 40 bits of entropy
        for (int i = 0; i < 20; i++) {
            String code = prefix + "-" + generateToken(8);
            if (!organizationRepository.existsByInviteCodeIgnoreCase(code)) return code;
        }
        return prefix + "-" + generateToken(10);
    }

    private static String generateToken(int length) {
        StringBuilder sb = new StringBuilder(length);
        for (int i = 0; i < length; i++) {
            sb.append(CODE_CHARS.charAt(RANDOM.nextInt(CODE_CHARS.length())));
        }
        return sb.toString();
    }

    private static LocalDateTime latestOf(LocalDateTime... dates) {
        LocalDateTime best = null;
        for (LocalDateTime d : dates) {
            if (d != null && (best == null || d.isAfter(best))) best = d;
        }
        return best;
    }
}
