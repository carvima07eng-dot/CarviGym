package com.carvigym.api.organization.service;

import com.carvigym.api.chat.dto.ChatMessageDTO;
import com.carvigym.api.chat.service.ChatService;
import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.common.exception.TooManyRequestsException;
import com.carvigym.api.organization.dto.*;
import com.carvigym.api.organization.entity.*;
import com.carvigym.api.organization.repository.*;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.workout.repository.WorkoutRepository;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.security.SecureRandom;
import java.time.Duration;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.*;

@Slf4j
@Service
@RequiredArgsConstructor
public class RetentionService {

    private static final int ANTI_SPAM_COOLDOWN_HOURS = 72;
    private static final String OFFER_CODE_CHARS = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
    private static final SecureRandom RANDOM = new SecureRandom();
    private static final Set<String> VALID_TRIGGERS = Set.of(
            "INACTIVE_7D", "INACTIVE_14D", "INACTIVE_21D", "EXPIRING_SOON", "TRIAL_ENDING");

    private final OrganizationAccessGuard accessGuard;
    private final OrganizationMemberRepository memberRepository;
    private final GymCheckInRepository checkInRepository;
    private final WorkoutRepository workoutRepository;
    private final RetentionPlaybookRepository playbookRepository;
    private final RetentionInterventionRepository interventionRepository;
    private final ChatService chatService;
    private final OrganizationAuditService auditService;
    private final ObjectMapper objectMapper;

    @Transactional(readOnly = true)
    public RetentionSummaryDTO getSummary(User actor, Long orgId) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.RETENTION_AUTOMATION);

        LocalDateTime since30d = LocalDateTime.now().minusDays(30);
        List<RetentionIntervention> recent = interventionRepository
                .findByOrganizationIdAndTriggeredAtAfterOrderByTriggeredAtDesc(orgId, since30d);

        Map<Long, OrganizationMember> membersByUser = new HashMap<>();
        for (OrganizationMember m : memberRepository.findByOrganizationIdOrderByJoinedAtAsc(orgId)) {
            membersByUser.put(m.getUser().getId(), m);
        }

        Set<Long> rescuedUsers = new HashSet<>();
        double recoveredMrr = 0.0;
        long openCount = 0;

        for (RetentionIntervention i : recent) {
            if ("RESCUED".equalsIgnoreCase(i.getStatus())) {
                Long uid = i.getUser().getId();
                if (rescuedUsers.add(uid)) {
                    OrganizationMember m = membersByUser.get(uid);
                    if (m != null && m.getMonthlyPriceEur() != null) {
                        recoveredMrr += m.getMonthlyPriceEur();
                    }
                }
            } else if ("OPEN".equalsIgnoreCase(i.getStatus())) {
                openCount++;
            }
        }

        long total = recent.size();
        double conversion = total == 0 ? 0.0
                : OrganizationAccessGuard.round1((rescuedUsers.size() * 100.0) / total);

        List<RetentionPlaybookDTO> playbooks = listPlaybooksInternal(orgId);

        return RetentionSummaryDTO.builder()
                .organizationId(orgId)
                .recoveredMrr30dEur(staff.getRole().canManageBillingAndSettings()
                        ? OrganizationAccessGuard.round1(recoveredMrr) : 0.0)
                .membersRescued30d(rescuedUsers.size())
                .totalInterventions30d(total)
                .openInterventions(openCount)
                .rescueConversionPct(conversion)
                .playbooks(playbooks)
                .recentInterventions(recent.stream().limit(30).map(this::toInterventionDTO).toList())
                .build();
    }

    @Transactional
    public RetentionInterventionDTO sendWinBackOffer(User actor, Long orgId, Long memberUserId,
                                                     SendRetentionOfferRequest req, String ipAddress) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.RETENTION_AUTOMATION);

        if (memberUserId.equals(actor.getId())) {
            throw new BadRequestException("No puedes enviarte una oferta win-back a ti mismo.");
        }
        // Lock target member FOR UPDATE to prevent concurrent 72h anti-spam cooldown bypass
        OrganizationMember target = memberRepository.findByOrganizationIdAndUserIdForUpdate(orgId, memberUserId)
                .filter(m -> m.getMembershipStatus() != MembershipStatus.LEFT)
                .orElseThrow(() -> new ResourceNotFoundException("Socio no encontrado en esta organización."));
        if (target.getRole().canManageOperations()) {
            throw new ForbiddenException("No se pueden enviar ofertas de retención a personal o dirección.");
        }
        if (target.getMembershipStatus() == MembershipStatus.PENDING) {
            throw new BadRequestException("No se pueden enviar ofertas win-back a solicitudes pendientes de aprobación.");
        }
        if (!staff.getRole().canManageBillingAndSettings()
                && (target.getAssignedCoach() == null || !target.getAssignedCoach().getId().equals(actor.getId()))) {
            throw new ForbiddenException("Solo dirección o el entrenador asignado pueden enviar ofertas win-back a este socio.");
        }

        LocalDateTime now = LocalDateTime.now();
        if (interventionRepository.existsByOrganizationIdAndUserIdAndTriggeredAtAfter(
                orgId, memberUserId, now.minusHours(ANTI_SPAM_COOLDOWN_HOURS))) {
            throw new TooManyRequestsException(
                    "Ya se envió una intervención de retención a este socio en las últimas 72 horas.",
                    ANTI_SPAM_COOLDOWN_HOURS * 3600L);
        }

        RetentionIntervention saved = dispatchOfferInternal(org, actor, target, null,
                req.getOfferType(), req.getOfferLabel(), req.getMessage(), req.getValidDays(), now);

        auditService.record(org, actor, "RETENTION_OFFER_SENT", "MEMBER", memberUserId,
                "Enviada oferta win-back " + saved.getOutcome() + " a " + OrganizationAccessGuard.displayName(target.getUser()),
                Map.of("offerCode", saved.getOutcome(), "offerType", req.getOfferType() != null ? req.getOfferType() : "FREE_PT_SESSION"),
                ipAddress);

        return toInterventionDTO(saved);
    }

    @Transactional
    public RetentionSummaryDTO.BatchOutreachResultDTO sendBatchOutreach(
            User actor, Long orgId, BatchOutreachRequest req, String ipAddress) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.RETENTION_AUTOMATION);

        LocalDateTime now = LocalDateTime.now();
        boolean isAdmin = staff.getRole().canManageBillingAndSettings();
        List<OrganizationMember> candidates;
        if (req.getUserIds() != null && !req.getUserIds().isEmpty()) {
            candidates = memberRepository.findByOrganizationIdAndUserIdIn(orgId, req.getUserIds()).stream()
                    .filter(m -> m.getMembershipStatus() != MembershipStatus.LEFT
                            && !m.getRole().canManageOperations()
                            && !m.getUser().getId().equals(actor.getId())
                            && (isAdmin || (m.getAssignedCoach() != null && m.getAssignedCoach().getId().equals(actor.getId()))))
                    .toList();
        } else {
            candidates = memberRepository.findByOrganizationIdOrderByJoinedAtAsc(orgId).stream()
                    .filter(m -> !m.getRole().canManageOperations()
                            && !m.getUser().getId().equals(actor.getId())
                            && (isAdmin || (m.getAssignedCoach() != null && m.getAssignedCoach().getId().equals(actor.getId()))))
                    .limit(50)
                    .toList();
        }

        int sent = 0;
        int skippedCooldown = 0;
        int skippedIneligible = 0;
        List<RetentionInterventionDTO> created = new ArrayList<>();

        for (OrganizationMember target : candidates) {
            Long uid = target.getUser().getId();
            if (target.getMembershipStatus() == MembershipStatus.PENDING || target.getMembershipStatus() == MembershipStatus.LEFT) {
                skippedIneligible++;
                continue;
            }
            if (interventionRepository.existsByOrganizationIdAndUserIdAndTriggeredAtAfter(
                    orgId, uid, now.minusHours(ANTI_SPAM_COOLDOWN_HOURS))) {
                skippedCooldown++;
                continue;
            }
            try {
                RetentionIntervention saved = dispatchOfferInternal(org, actor, target, null,
                        req.getOfferType(), req.getOfferLabel(), req.getMessage(), req.getValidDays(), now);
                created.add(toInterventionDTO(saved));
                sent++;
            } catch (Exception ex) {
                log.debug("Skipped batch outreach for user {}: {}", uid, ex.getMessage());
                skippedIneligible++;
            }
        }

        auditService.record(org, actor, "RETENTION_BATCH_OUTREACH", "ORGANIZATION", orgId,
                "Campaña batch de retención enviada a " + sent + " socios (" + skippedCooldown + " en cooldown 72h)",
                Map.of("sent", sent, "skippedCooldown", skippedCooldown, "skippedIneligible", skippedIneligible),
                ipAddress);

        return RetentionSummaryDTO.BatchOutreachResultDTO.builder()
                .sentCount(sent)
                .skippedCooldownCount(skippedCooldown)
                .skippedIneligibleCount(skippedIneligible)
                .interventions(created)
                .build();
    }

    @Transactional
    public RetentionInterventionDTO redeemOffer(User actor, Long orgId, String offerCode, String ipAddress) {
        OrganizationMember actorMember = accessGuard.requireMember(orgId, actor.getId());
        Organization org = actorMember.getOrganization();
        String code = offerCode != null ? offerCode.trim().toUpperCase(Locale.ROOT) : "";

        // Acquire PESSIMISTIC_WRITE lock to prevent concurrent double-redeem EXTENSION_7D stacking!
        RetentionIntervention intervention = interventionRepository
                .findByOrganizationIdAndOutcomeIgnoreCaseForUpdate(orgId, code)
                .orElseThrow(() -> new ResourceNotFoundException("Código de oferta win-back no encontrado en este club."));

        boolean isTargetUser = intervention.getUser().getId().equals(actor.getId());
        boolean isStaff = actorMember.getRole().canManageOperations() && actorMember.getMembershipStatus().isStaffOperational();
        if (!isTargetUser && !isStaff) {
            throw new ForbiddenException("No tienes permiso para canjear esta oferta.");
        }
        if (!"OPEN".equalsIgnoreCase(intervention.getStatus())) {
            throw new BadRequestException("Esta oferta ya ha sido canjeada o cerrada (" + intervention.getStatus() + ").");
        }

        OfferMetadata meta = parseOfferMetadata(intervention.getNotes());
        if (meta.expiresAt != null && meta.expiresAt.isBefore(LocalDate.now())) {
            intervention.setStatus("EXPIRED");
            intervention.setResolvedAt(LocalDateTime.now());
            interventionRepository.save(intervention);
            throw new BadRequestException("Esta oferta win-back ha caducado.");
        }

        LocalDateTime now = LocalDateTime.now();
        intervention.setStatus("RESCUED");
        intervention.setResolvedAt(now);
        interventionRepository.save(intervention);

        // Apply safe extension benefit if EXTENSION_7D and member currently eligible
        if ("EXTENSION_7D".equalsIgnoreCase(meta.offerType)) {
            memberRepository.findByOrganizationIdAndUserId(orgId, intervention.getUser().getId())
                    .filter(m -> m.getMembershipStatus().canCheckIn())
                    .ifPresent(m -> {
                        LocalDate base = (m.getRenewalDate() != null && m.getRenewalDate().isAfter(LocalDate.now()))
                                ? m.getRenewalDate() : LocalDate.now();
                        m.setRenewalDate(base.plusDays(7));
                        memberRepository.save(m);
                    });
        }

        auditService.record(org, actor, "RETENTION_OFFER_REDEEMED", "MEMBER", intervention.getUser().getId(),
                "Oferta win-back " + intervention.getOutcome() + " canjeada para "
                        + OrganizationAccessGuard.displayName(intervention.getUser()),
                Map.of("offerCode", intervention.getOutcome(), "redeemedByUserId", actor.getId()),
                ipAddress);

        return toInterventionDTO(intervention);
    }

    @Transactional(readOnly = true)
    public List<RetentionPlaybookDTO> listPlaybooks(User actor, Long orgId) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        accessGuard.requireFeature(staff.getOrganization(), OrganizationFeature.RETENTION_AUTOMATION);
        return listPlaybooksInternal(orgId);
    }

    @Transactional(readOnly = true)
    public RetentionPlaybookDTO getPlaybook(User actor, Long orgId, String triggerType) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        accessGuard.requireFeature(staff.getOrganization(), OrganizationFeature.RETENTION_AUTOMATION);
        String normalizedTrigger = triggerType != null ? triggerType.trim().toUpperCase(Locale.ROOT) : "";
        if (!VALID_TRIGGERS.contains(normalizedTrigger)) {
            throw new BadRequestException("Tipo de disparador no válido. Usa: " + String.join(", ", VALID_TRIGGERS));
        }
        return playbookRepository.findByOrganizationIdAndTriggerType(orgId, normalizedTrigger)
                .map(RetentionService::toPlaybookDTO)
                .orElseGet(() -> RetentionPlaybookDTO.builder()
                        .organizationId(orgId)
                        .triggerType(normalizedTrigger)
                        .name(defaultPlaybookName(normalizedTrigger))
                        .inactivityDays(defaultDaysFor(normalizedTrigger))
                        .channel("INACTIVE_21D".equals(normalizedTrigger) ? "WINBACK_OFFER" : "CHAT_NUDGE")
                        .messageTemplate(defaultPlaybookTemplate(normalizedTrigger))
                        .active(false)
                        .build());
    }

    @Transactional
    public RetentionPlaybookDTO upsertPlaybook(User actor, Long orgId, String triggerType,
                                               UpdateRetentionPlaybookRequest req, String ipAddress) {
        OrganizationMember admin = accessGuard.requireAdmin(orgId, actor.getId());
        Organization org = admin.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.RETENTION_AUTOMATION);

        String normalizedTrigger = triggerType != null ? triggerType.trim().toUpperCase(Locale.ROOT) : "";
        if (!VALID_TRIGGERS.contains(normalizedTrigger)) {
            throw new BadRequestException("Tipo de disparador no válido. Usa: " + String.join(", ", VALID_TRIGGERS));
        }

        LocalDateTime now = LocalDateTime.now();
        RetentionPlaybook playbook = playbookRepository.findByOrganizationIdAndTriggerType(orgId, normalizedTrigger)
                .orElseGet(() -> RetentionPlaybook.builder()
                        .organization(org)
                        .triggerType(normalizedTrigger)
                        .createdBy(actor)
                        .createdAt(now)
                        .build());
        playbook.setName(req.getName().trim());
        playbook.setInactivityDays(req.getInactivityDays() != null ? req.getInactivityDays() : defaultDaysFor(normalizedTrigger));
        playbook.setChannel(req.getChannel() != null ? req.getChannel().trim().toUpperCase(Locale.ROOT) : "CHAT_NUDGE");
        playbook.setMessageTemplate(req.getMessageTemplate().trim());
        playbook.setActive(!Boolean.FALSE.equals(req.getActive()));
        playbook.setUpdatedAt(now);
        playbook = playbookRepository.save(playbook);

        auditService.record(org, actor, "RETENTION_PLAYBOOK_UPDATED", "RETENTION_PLAYBOOK", playbook.getId(),
                "Actualizado playbook de retención " + normalizedTrigger + " (activo=" + playbook.getActive() + ")",
                Map.of("triggerType", normalizedTrigger, "inactivityDays", playbook.getInactivityDays(),
                        "active", playbook.getActive()),
                ipAddress);

        return toPlaybookDTO(playbook);
    }

    /**
     * Daily 09:00 job:
     * 1) Attributes OPEN interventions from last 30d as RESCUED if member checked in or trained since trigger.
     * 2) Runs active retention playbooks on non-demo orgs with non-null chatSenderId = assignedCoach ?? org.owner.
     */
    @Scheduled(cron = "0 0 9 * * *")
    @Transactional
    public void runDailyPlaybooksAndAttribution() {
        LocalDateTime now = LocalDateTime.now();
        LocalDateTime since30d = now.minusDays(30);

        // Phase 1: Attribution
        List<RetentionIntervention> openInterventions = interventionRepository
                .findByStatusInAndTriggeredAtAfter(List.of("OPEN"), since30d);
        for (RetentionIntervention i : openInterventions) {
            Long orgId = i.getOrganization().getId();
            Long uid = i.getUser().getId();
            LocalDateTime lastCi = checkInRepository.findLastCheckInEver(orgId, uid);
            boolean returned = lastCi != null && lastCi.isAfter(i.getTriggeredAt());
            if (!returned) {
                List<Object[]> lastW = workoutRepository.findLastFinishedByUsers(List.of(uid));
                if (!lastW.isEmpty() && lastW.get(0)[1] instanceof LocalDateTime wdt && wdt.isAfter(i.getTriggeredAt())) {
                    returned = true;
                }
            }
            if (returned) {
                i.setStatus("RESCUED");
                i.setResolvedAt(now);
                interventionRepository.save(i);
            }
        }

        // Phase 2: Active playbooks
        List<RetentionPlaybook> activePlaybooks = playbookRepository.findByActiveTrue();
        for (RetentionPlaybook pb : activePlaybooks) {
            Organization org = pb.getOrganization();
            if (Boolean.TRUE.equals(org.getIsDemo())
                    || !org.effectiveSubscriptionTier().includes(OrganizationFeature.RETENTION_AUTOMATION)) {
                continue;
            }
            User fallbackSender = org.getOwner();
            if (fallbackSender == null) continue;

            List<OrganizationMember> members = memberRepository.findByOrganizationIdOrderByJoinedAtAsc(org.getId());
            for (OrganizationMember m : members) {
                if (m.getRole().canManageOperations() || !m.getMembershipStatus().canCheckIn()) continue;
                Long uid = m.getUser().getId();
                if (interventionRepository.existsByOrganizationIdAndUserIdAndTriggeredAtAfter(
                        org.getId(), uid, now.minusHours(ANTI_SPAM_COOLDOWN_HOURS))) {
                    continue;
                }
                if (matchesPlaybook(pb, org.getId(), m, now)) {
                    User sender = m.getAssignedCoach() != null ? m.getAssignedCoach() : fallbackSender;
                    if (sender.getId().equals(uid)) continue;
                    try {
                        String rendered = pb.getMessageTemplate()
                                .replace("{nombre}", OrganizationAccessGuard.displayName(m.getUser()))
                                .replace("{club}", org.getName());
                        dispatchOfferInternal(org, sender, m, pb,
                                "WINBACK_OFFER".equals(pb.getChannel()) ? "FREE_PT_SESSION" : "CUSTOM",
                                pb.getName(), rendered, 14, now);
                    } catch (Exception ex) {
                        log.debug("Playbook {} skipped user {}: {}", pb.getId(), uid, ex.getMessage());
                    }
                }
            }
        }
    }

    private boolean matchesPlaybook(RetentionPlaybook pb, Long orgId, OrganizationMember m, LocalDateTime now) {
        LocalDate today = now.toLocalDate();
        return switch (pb.getTriggerType()) {
            case "EXPIRING_SOON" -> m.getRenewalDate() != null
                    && !m.getRenewalDate().isBefore(today)
                    && !m.getRenewalDate().isAfter(today.plusDays(5));
            case "TRIAL_ENDING" -> m.getMembershipStatus() == MembershipStatus.TRIAL
                    && m.getRenewalDate() != null
                    && !m.getRenewalDate().isAfter(today.plusDays(3));
            default -> {
                Long uid = m.getUser().getId();
                LocalDateTime lastCi = checkInRepository.findLastCheckInEver(orgId, uid);
                LocalDateTime lastW = null;
                List<Object[]> wRows = workoutRepository.findLastFinishedByUsers(List.of(uid));
                if (!wRows.isEmpty() && wRows.get(0)[1] instanceof LocalDateTime wdt) {
                    lastW = wdt;
                }
                LocalDateTime lastActivity = (lastW != null && (lastCi == null || lastW.isAfter(lastCi))) ? lastW : lastCi;
                LocalDateTime ref = lastActivity != null ? lastActivity : m.getJoinedAt();
                long inactiveDays = ref != null ? Math.max(0, Duration.between(ref, now).toDays()) : 0;
                int threshold = pb.getInactivityDays() != null ? pb.getInactivityDays() : 14;
                yield inactiveDays >= threshold;
            }
        };
    }

    private RetentionIntervention dispatchOfferInternal(Organization org, User sender, OrganizationMember target,
                                                        RetentionPlaybook playbook, String offerType, String offerLabel,
                                                        String message, Integer validDays, LocalDateTime now) {
        String code = generateUniqueOfferCode(org.getId());
        String type = offerType != null && !offerType.isBlank() ? offerType.trim().toUpperCase(Locale.ROOT) : "FREE_PT_SESSION";
        String label = (offerLabel != null && !offerLabel.isBlank()) ? offerLabel.trim() : defaultLabelFor(type);
        int days = validDays != null && validDays > 0 ? Math.min(60, validDays) : 14;
        LocalDate expiresAt = now.toLocalDate().plusDays(days);

        String chatText = "[" + org.getName() + " · Oferta " + code + "] " + message.trim()
                + " · Beneficio: " + label + " (válido hasta " + expiresAt + ")";
        if (chatText.length() > ChatService.MAX_MESSAGE_LENGTH) {
            chatText = chatText.substring(0, ChatService.MAX_MESSAGE_LENGTH);
        }

        Long chatMessageId = null;
        try {
            ChatMessageDTO sent = chatService.sendMessage(sender.getId(), target.getUser().getId(), chatText);
            chatMessageId = sent.getId();
        } catch (Exception ex) {
            log.debug("Retention chat push skipped for user {}: {}", target.getUser().getId(), ex.getMessage());
        }

        Long targetUid = target.getUser().getId();
        LocalDateTime thirtyDaysAgo = now.minusDays(30);
        long workouts30d = 0;
        LocalDateTime lastW = null;
        List<Object[]> wSummary = workoutRepository.summarizeFinishedByUsersSince(List.of(targetUid), thirtyDaysAgo);
        if (!wSummary.isEmpty()) {
            workouts30d = ((Number) wSummary.get(0)[1]).longValue();
            lastW = (LocalDateTime) wSummary.get(0)[3];
        }
        if (lastW == null) {
            List<Object[]> lastEver = workoutRepository.findLastFinishedByUsers(List.of(targetUid));
            if (!lastEver.isEmpty() && lastEver.get(0)[1] instanceof LocalDateTime wdt) {
                lastW = wdt;
            }
        }
        long checkIns30d = 0;
        LocalDateTime lastCi = null;
        List<Object[]> ciRows = checkInRepository.summarizeSingleUserSince(org.getId(), targetUid, thirtyDaysAgo);
        if (!ciRows.isEmpty()) {
            lastCi = (LocalDateTime) ciRows.get(0)[1];
            checkIns30d = ((Number) ciRows.get(0)[2]).longValue();
        }
        if (lastCi == null) {
            lastCi = checkInRepository.findLastCheckInEver(org.getId(), targetUid);
        }
        LocalDateTime lastActivity = (lastW != null && (lastCi == null || lastW.isAfter(lastCi))) ? lastW : lastCi;
        int daysInactive = lastActivity != null
                ? (int) Math.max(0, Duration.between(lastActivity, now).toDays())
                : (int) Math.max(0, Duration.between(target.getJoinedAt(), now).toDays());
        OrganizationService.ChurnEvaluation eval = OrganizationService.evaluateChurnRisk(
                target, daysInactive, workouts30d + checkIns30d, now);

        String notesJson = buildSafeOfferNotesJson(code, type, label, expiresAt, message.trim());

        RetentionIntervention intervention = RetentionIntervention.builder()
                .organization(org)
                .playbook(playbook)
                .user(target.getUser())
                .assignedStaff(sender)
                .riskScore((double) eval.score())
                .status("OPEN")
                .outcome(code)
                .notes(notesJson)
                .chatMessageId(chatMessageId)
                .triggeredAt(now)
                .build();
        intervention = interventionRepository.save(intervention);

        target.setLastOutreachAt(now);
        memberRepository.save(target);
        return intervention;
    }

    private List<RetentionPlaybookDTO> listPlaybooksInternal(Long orgId) {
        Map<String, RetentionPlaybook> byTrigger = new HashMap<>();
        for (RetentionPlaybook p : playbookRepository.findByOrganizationIdOrderByTriggerTypeAsc(orgId)) {
            byTrigger.put(p.getTriggerType(), p);
        }
        List<RetentionPlaybookDTO> result = new ArrayList<>();
        for (String trigger : List.of("INACTIVE_7D", "INACTIVE_14D", "INACTIVE_21D", "EXPIRING_SOON", "TRIAL_ENDING")) {
            RetentionPlaybook existing = byTrigger.get(trigger);
            if (existing != null) {
                result.add(toPlaybookDTO(existing));
            } else {
                result.add(RetentionPlaybookDTO.builder()
                        .organizationId(orgId)
                        .triggerType(trigger)
                        .name(defaultPlaybookName(trigger))
                        .inactivityDays(defaultDaysFor(trigger))
                        .channel("INACTIVE_21D".equals(trigger) ? "WINBACK_OFFER" : "CHAT_NUDGE")
                        .messageTemplate(defaultPlaybookTemplate(trigger))
                        .active(false)
                        .build());
            }
        }
        return result;
    }

    private String generateUniqueOfferCode(Long orgId) {
        for (int attempt = 0; attempt < 20; attempt++) {
            StringBuilder sb = new StringBuilder("WIN-");
            for (int i = 0; i < 5; i++) {
                sb.append(OFFER_CODE_CHARS.charAt(RANDOM.nextInt(OFFER_CODE_CHARS.length())));
            }
            String candidate = sb.toString();
            if (!interventionRepository.existsByOrganizationIdAndOutcomeIgnoreCase(orgId, candidate)) {
                return candidate;
            }
        }
        return "WIN-" + UUID.randomUUID().toString().substring(0, 6).toUpperCase(Locale.ROOT);
    }

    private record OfferMetadata(String offerType, String offerLabel, LocalDate expiresAt, String message) {}

    private String buildSafeOfferNotesJson(String code, String type, String label, LocalDate expiresAt, String message) {
        String safeLabel = OrganizationAccessGuard.clamp(label, 70);
        int msgBudget = 200;
        while (msgBudget >= 0) {
            try {
                Map<String, String> payload = new LinkedHashMap<>();
                payload.put("offerCode", code);
                payload.put("offerType", type);
                payload.put("offerLabel", safeLabel);
                payload.put("expiresAt", expiresAt.toString());
                if (msgBudget > 0) {
                    payload.put("message", OrganizationAccessGuard.clamp(message, msgBudget));
                }
                String serialized = objectMapper.writeValueAsString(payload);
                if (serialized.length() <= 500) {
                    return serialized;
                }
            } catch (Exception ignored) {
                break;
            }
            msgBudget = msgBudget > 40 ? msgBudget - 40 : (msgBudget > 0 ? 0 : -1);
        }
        return "{\"offerCode\":\"" + code + "\",\"offerType\":\"" + type + "\",\"expiresAt\":\"" + expiresAt + "\"}";
    }

    private OfferMetadata parseOfferMetadata(String notes) {
        if (notes == null || notes.isBlank()) {
            return new OfferMetadata(null, null, null, null);
        }
        try {
            JsonNode n = objectMapper.readTree(notes);
            String type = n.hasNonNull("offerType") ? n.get("offerType").asText() : null;
            String label = n.hasNonNull("offerLabel") ? n.get("offerLabel").asText() : null;
            LocalDate exp = n.hasNonNull("expiresAt") ? LocalDate.parse(n.get("expiresAt").asText()) : null;
            String msg = n.hasNonNull("message") ? n.get("message").asText() : notes;
            return new OfferMetadata(type, label, exp, msg);
        } catch (Exception e) {
            return new OfferMetadata(null, null, null, notes);
        }
    }

    private RetentionInterventionDTO toInterventionDTO(RetentionIntervention i) {
        OfferMetadata meta = parseOfferMetadata(i.getNotes());
        return RetentionInterventionDTO.builder()
                .id(i.getId())
                .organizationId(i.getOrganization().getId())
                .userId(i.getUser().getId())
                .memberName(OrganizationAccessGuard.displayName(i.getUser()))
                .assignedStaffUserId(i.getAssignedStaff() != null ? i.getAssignedStaff().getId() : null)
                .assignedStaffName(i.getAssignedStaff() != null ? OrganizationAccessGuard.displayName(i.getAssignedStaff()) : null)
                .riskScore(i.getRiskScore())
                .status(i.getStatus())
                .offerCode(i.getOutcome())
                .offerType(meta.offerType)
                .offerLabel(meta.offerLabel)
                .offerExpiresAt(meta.expiresAt)
                .message(meta.message)
                .chatMessageId(i.getChatMessageId())
                .triggeredAt(i.getTriggeredAt())
                .resolvedAt(i.getResolvedAt())
                .build();
    }

    private static RetentionPlaybookDTO toPlaybookDTO(RetentionPlaybook p) {
        return RetentionPlaybookDTO.builder()
                .id(p.getId())
                .organizationId(p.getOrganization().getId())
                .name(p.getName())
                .triggerType(p.getTriggerType())
                .inactivityDays(p.getInactivityDays())
                .channel(p.getChannel())
                .messageTemplate(p.getMessageTemplate())
                .active(Boolean.TRUE.equals(p.getActive()))
                .updatedAt(p.getUpdatedAt())
                .build();
    }

    private static String defaultLabelFor(String offerType) {
        return switch (offerType) {
            case "FREE_PT_SESSION" -> "1 Sesión PT de Valoración Gratis";
            case "DISCOUNT_20" -> "20% de descuento en tu próxima mensualidad";
            case "EXTENSION_7D" -> "+7 días extra de suscripción";
            case "GUEST_PASS" -> "Pase de invitado gratuito para entrenar con un amigo";
            default -> "Beneficio exclusivo de fidelización";
        };
    }

    private static int defaultDaysFor(String trigger) {
        return switch (trigger) {
            case "INACTIVE_7D" -> 7;
            case "INACTIVE_21D" -> 21;
            case "EXPIRING_SOON" -> 5;
            case "TRIAL_ENDING" -> 3;
            default -> 14;
        };
    }

    private static String defaultPlaybookName(String trigger) {
        return switch (trigger) {
            case "INACTIVE_7D" -> "Chequeo amistoso 7 días sin visita";
            case "INACTIVE_14D" -> "Rescate proactivo 14 días inactivo";
            case "INACTIVE_21D" -> "Oferta Win-Back 21 días en riesgo crítico";
            case "EXPIRING_SOON" -> "Recordatorio de renovación próxima";
            case "TRIAL_ENDING" -> "Conversión de prueba 14 días";
            default -> "Playbook de retención";
        };
    }

    private static String defaultPlaybookTemplate(String trigger) {
        return switch (trigger) {
            case "INACTIVE_7D" -> "¡Hola {nombre}! Te echamos de menos esta semana en {club}. ¿Te ajustamos la rutina para volver con fuerza?";
            case "INACTIVE_21D" -> "¡Hola {nombre}! Queremos verte de vuelta en {club}: te regalamos una sesión PT de reactivación esta semana.";
            case "TRIAL_ENDING" -> "¡Hola {nombre}! Tu prueba en {club} termina pronto. Reserva tu valoración gratuita con tu coach.";
            default -> "¡Hola {nombre}! Llevas unos días sin pasar por {club}. Escríbenos si necesitas adaptar tu plan.";
        };
    }
}
