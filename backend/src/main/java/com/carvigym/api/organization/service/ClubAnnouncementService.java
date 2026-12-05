package com.carvigym.api.organization.service;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.organization.dto.ClubAnnouncementDTO;
import com.carvigym.api.organization.dto.CreateAnnouncementRequest;
import com.carvigym.api.organization.dto.OrgLiveEventDTO;
import com.carvigym.api.organization.dto.UpdateAnnouncementRequest;
import com.carvigym.api.organization.entity.*;
import com.carvigym.api.organization.repository.ClubAnnouncementReadRepository;
import com.carvigym.api.organization.repository.ClubAnnouncementRepository;
import com.carvigym.api.organization.repository.GymCheckInRepository;
import com.carvigym.api.organization.repository.OrganizationMemberRepository;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.workout.repository.WorkoutRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.transaction.support.TransactionTemplate;

import java.time.Duration;
import java.time.LocalDateTime;
import java.util.*;

@Service
@RequiredArgsConstructor
public class ClubAnnouncementService {

    private final OrganizationAccessGuard accessGuard;
    private final ClubAnnouncementRepository announcementRepository;
    private final ClubAnnouncementReadRepository readRepository;
    private final OrganizationMemberRepository memberRepository;
    private final GymCheckInRepository checkInRepository;
    private final WorkoutRepository workoutRepository;
    private final UserRepository userRepository;
    private final OrganizationAuditService auditService;
    private final SimpMessagingTemplate messagingTemplate;
    private final PlatformTransactionManager transactionManager;

    @Transactional(readOnly = true)
    public List<ClubAnnouncementDTO> listAnnouncements(User viewer, Long orgId) {
        OrganizationMember member = accessGuard.requireMember(orgId, viewer.getId());
        return listVisibleForMember(member, 50);
    }

    @Transactional(readOnly = true)
    public List<ClubAnnouncementDTO> listVisibleForMember(OrganizationMember viewerMember, int limit) {
        if (!viewerMember.getMembershipStatus().canCheckIn()) {
            return List.of();
        }
        Long orgId = viewerMember.getOrganization().getId();
        boolean isStaff = viewerMember.getRole().canManageOperations()
                && viewerMember.getMembershipStatus().isStaffOperational();
        LocalDateTime now = LocalDateTime.now();

        List<ClubAnnouncement> raw = announcementRepository.findByOrganizationIdOrderByPinnedDescCreatedAtDesc(orgId);
        if (raw.isEmpty()) return List.of();

        Boolean[] cachedAtRisk = {null};
        List<ClubAnnouncement> filtered = new ArrayList<>();
        for (ClubAnnouncement a : raw) {
            if (!isVisibleToMember(a, viewerMember, isStaff, orgId, now, cachedAtRisk)) {
                continue;
            }
            filtered.add(a);
            if (filtered.size() >= limit) break;
        }
        if (filtered.isEmpty()) return List.of();

        List<Long> ids = filtered.stream().map(ClubAnnouncement::getId).toList();
        Set<Long> readByMeIds = readRepository.findReadAnnouncementIdsByUser(viewerMember.getUser().getId(), ids);
        Map<Long, Long> readCounts = new HashMap<>();
        long activeDenominator = 1L;
        if (isStaff) {
            for (Object[] row : readRepository.countReadsByAnnouncementIds(ids)) {
                readCounts.put(((Number) row[0]).longValue(), ((Number) row[1]).longValue());
            }
            activeDenominator = Math.max(1L, memberRepository.countByOrganizationId(orgId));
        }

        final long denom = activeDenominator;
        return filtered.stream()
                .map(a -> toDTO(a, readByMeIds.contains(a.getId()), isStaff ? readCounts.getOrDefault(a.getId(), 0L) : null,
                        isStaff ? Math.min(100.0, OrganizationAccessGuard.round1((readCounts.getOrDefault(a.getId(), 0L) * 100.0) / denom)) : null))
                .toList();
    }

    @Transactional(readOnly = true)
    public List<ClubAnnouncementDTO> listPublicWallboardAnnouncements(Long orgId, int limit) {
        LocalDateTime now = LocalDateTime.now();
        return announcementRepository.findByOrganizationIdOrderByPinnedDescCreatedAtDesc(orgId).stream()
                .filter(a -> a.getExpiresAt() == null || !a.getExpiresAt().isBefore(now))
                .filter(a -> a.getAudienceScope() == null || "ALL".equalsIgnoreCase(a.getAudienceScope()))
                .limit(limit)
                .map(a -> toDTO(a, null, null, null))
                .toList();
    }

    @Transactional
    public ClubAnnouncementDTO createAnnouncement(User actor, Long orgId, CreateAnnouncementRequest req, String ipAddress) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.CLUB_ANNOUNCEMENTS);

        String scope = req.getAudienceScope() != null && !req.getAudienceScope().isBlank()
                ? req.getAudienceScope().trim().toUpperCase(Locale.ROOT) : "ALL";
        String priority = req.getPriority() != null && !req.getPriority().isBlank()
                ? req.getPriority().trim().toUpperCase(Locale.ROOT) : "NORMAL";

        if (!"ALL".equals(scope) || "URGENT".equals(priority)) {
            accessGuard.requireFeature(org, OrganizationFeature.BROADCAST_TARGETING);
        }

        String targetDepartment = null;
        User targetCoach = null;
        if ("DEPARTMENT".equals(scope)) {
            targetDepartment = OrganizationAccessGuard.trimOrNull(req.getTargetDepartment());
            if (targetDepartment == null) {
                throw new BadRequestException("Indica el departamento destino para este aviso segmentado.");
            }
        } else if ("COACH_CLIENTS".equals(scope)) {
            Long coachId = req.getTargetCoachUserId() != null ? req.getTargetCoachUserId() : actor.getId();
            targetCoach = memberRepository.findByOrganizationIdAndUserId(orgId, coachId)
                    .filter(m -> m.getRole().canManageOperations() && m.getMembershipStatus().isStaffOperational())
                    .map(OrganizationMember::getUser)
                    .orElseThrow(() -> new BadRequestException("El entrenador destino no pertenece al personal activo del club."));
        }

        LocalDateTime now = LocalDateTime.now();
        if (req.getExpiresAt() != null && !req.getExpiresAt().isAfter(now)) {
            throw new BadRequestException("La fecha de expiración del aviso debe ser futura.");
        }

        ClubAnnouncement ann = ClubAnnouncement.builder()
                .organization(org)
                .author(actor)
                .title(req.getTitle().trim())
                .content(req.getContent().trim())
                .category(req.getCategory() != null && !req.getCategory().isBlank()
                        ? req.getCategory().trim().toUpperCase(Locale.ROOT) : "GENERAL")
                .pinned(Boolean.TRUE.equals(req.getPinned()))
                .audienceScope(scope)
                .targetDepartment(targetDepartment)
                .targetCoach(targetCoach)
                .priority(priority)
                .expiresAt(req.getExpiresAt())
                .createdAt(now)
                .updatedAt(now)
                .build();
        ann = announcementRepository.save(ann);

        auditService.record(org, actor, "ANNOUNCEMENT_CREATED", "ANNOUNCEMENT", ann.getId(),
                "Publicado aviso [" + priority + "/" + scope + "]: " + ann.getTitle(),
                Map.of("audienceScope", scope, "priority", priority, "pinned", ann.getPinned()),
                ipAddress);

        String publicSummary = "ALL".equals(scope)
                ? "Nuevo aviso: " + ann.getTitle()
                : "Nuevo aviso segmentado publicado en el tablón";
        publishPublicEventAfterCommit(orgId, "ANNOUNCEMENT_CREATED", publicSummary, ann.getId());

        return toDTO(ann, false, 0L, 0.0);
    }

    @Transactional
    public ClubAnnouncementDTO updateAnnouncement(User actor, Long orgId, Long announcementId,
                                                  UpdateAnnouncementRequest req, String ipAddress) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();
        ClubAnnouncement ann = announcementRepository.findByIdAndOrganizationId(announcementId, orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Aviso no encontrado en este club."));

        boolean isAuthor = ann.getAuthor() != null && ann.getAuthor().getId().equals(actor.getId());
        if (!isAuthor && !staff.getRole().canManageBillingAndSettings()) {
            throw new ForbiddenException("Solo el autor o la dirección pueden editar este aviso.");
        }

        String nextScope = req.getAudienceScope() != null
                ? req.getAudienceScope().trim().toUpperCase(Locale.ROOT) : ann.getAudienceScope();
        String nextPriority = req.getPriority() != null
                ? req.getPriority().trim().toUpperCase(Locale.ROOT) : ann.getPriority();
        if (!"ALL".equals(nextScope) || "URGENT".equals(nextPriority)) {
            accessGuard.requireFeature(org, OrganizationFeature.BROADCAST_TARGETING);
        }

        if (req.getTitle() != null && !req.getTitle().isBlank()) ann.setTitle(req.getTitle().trim());
        if (req.getContent() != null && !req.getContent().isBlank()) ann.setContent(req.getContent().trim());
        if (req.getCategory() != null && !req.getCategory().isBlank()) {
            ann.setCategory(req.getCategory().trim().toUpperCase(Locale.ROOT));
        }
        if (req.getPinned() != null) ann.setPinned(req.getPinned());
        ann.setAudienceScope(nextScope);
        ann.setPriority(nextPriority);

        if ("DEPARTMENT".equals(nextScope)) {
            String dept = req.getTargetDepartment() != null
                    ? OrganizationAccessGuard.trimOrNull(req.getTargetDepartment())
                    : ann.getTargetDepartment();
            if (dept == null) {
                throw new BadRequestException("Indica el departamento destino para este aviso segmentado.");
            }
            ann.setTargetDepartment(dept);
            ann.setTargetCoach(null);
        } else if ("COACH_CLIENTS".equals(nextScope)) {
            Long coachId = req.getTargetCoachUserId() != null
                    ? req.getTargetCoachUserId()
                    : (ann.getTargetCoach() != null ? ann.getTargetCoach().getId() : actor.getId());
            User targetCoach = memberRepository.findByOrganizationIdAndUserId(orgId, coachId)
                    .filter(m -> m.getRole().canManageOperations() && m.getMembershipStatus().isStaffOperational())
                    .map(OrganizationMember::getUser)
                    .orElseThrow(() -> new BadRequestException("El entrenador destino no pertenece al personal activo del club."));
            ann.setTargetCoach(targetCoach);
            ann.setTargetDepartment(null);
        } else {
            ann.setTargetDepartment(null);
            ann.setTargetCoach(null);
        }

        LocalDateTime now = LocalDateTime.now();
        if (Boolean.TRUE.equals(req.getClearExpiresAt())) {
            ann.setExpiresAt(null);
        } else if (req.getExpiresAt() != null) {
            if (!req.getExpiresAt().isAfter(now)) {
                throw new BadRequestException("La fecha de expiración del aviso debe ser futura.");
            }
            ann.setExpiresAt(req.getExpiresAt());
        }

        ann.setUpdatedAt(now);
        ann = announcementRepository.save(ann);

        auditService.record(org, actor, "ANNOUNCEMENT_UPDATED", "ANNOUNCEMENT", ann.getId(),
                "Actualizado aviso: " + ann.getTitle(),
                Map.of("audienceScope", ann.getAudienceScope(), "priority", ann.getPriority()),
                ipAddress);

        publishPublicEventAfterCommit(orgId, "ANNOUNCEMENT_UPDATED", "Aviso actualizado en el tablón", ann.getId());

        long reads = readRepository.countByAnnouncementId(ann.getId());
        long denom = Math.max(1L, memberRepository.countByOrganizationId(orgId));
        return toDTO(ann, readRepository.existsByAnnouncementIdAndUserId(ann.getId(), actor.getId()),
                reads, Math.min(100.0, OrganizationAccessGuard.round1((reads * 100.0) / denom)));
    }

    @Transactional
    public void deleteAnnouncement(User actor, Long orgId, Long announcementId, String ipAddress) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        ClubAnnouncement ann = announcementRepository.findByIdAndOrganizationId(announcementId, orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Aviso no encontrado en este club."));

        boolean isAuthor = ann.getAuthor() != null && ann.getAuthor().getId().equals(actor.getId());
        if (!isAuthor && !staff.getRole().canManageBillingAndSettings()) {
            throw new ForbiddenException("Solo el autor o la dirección pueden eliminar este aviso.");
        }

        String title = ann.getTitle();
        readRepository.deleteByAnnouncementId(announcementId);
        announcementRepository.delete(ann);

        auditService.record(staff.getOrganization(), actor, "ANNOUNCEMENT_DELETED", "ANNOUNCEMENT", announcementId,
                "Eliminado aviso: " + title, Map.of("title", title), ipAddress);

        publishPublicEventAfterCommit(orgId, "ANNOUNCEMENT_DELETED", "Aviso eliminado del tablón", announcementId);
    }

    @Transactional
    public ClubAnnouncementDTO markRead(User actor, Long orgId, Long announcementId) {
        OrganizationMember member = accessGuard.requireActiveMember(orgId, actor.getId());
        ClubAnnouncement ann = announcementRepository.findByIdAndOrganizationId(announcementId, orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Aviso no encontrado en este club."));

        boolean isStaff = member.getRole().canManageOperations() && member.getMembershipStatus().isStaffOperational();
        if (!isVisibleToMember(ann, member, isStaff, orgId, LocalDateTime.now(), new Boolean[]{null})) {
            throw new ForbiddenException("No tienes acceso a este aviso.");
        }

        if (!readRepository.existsByAnnouncementIdAndUserId(announcementId, actor.getId())) {
            try {
                TransactionTemplate tx = new TransactionTemplate(transactionManager);
                tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
                tx.executeWithoutResult(status -> {
                    if (!readRepository.existsByAnnouncementIdAndUserId(announcementId, actor.getId())) {
                        readRepository.saveAndFlush(ClubAnnouncementRead.builder()
                                .announcement(announcementRepository.getReferenceById(announcementId))
                                .user(userRepository.getReferenceById(actor.getId()))
                                .readAt(LocalDateTime.now())
                                .build());
                    }
                });
            } catch (DataIntegrityViolationException ignored) {
                // Concurrent duplicate read receipt rolled back cleanly inside REQUIRES_NEW without poisoning outer tx
            }
        }

        Long readCount = isStaff ? readRepository.countByAnnouncementId(announcementId) : null;
        Double readRate = null;
        if (isStaff && readCount != null) {
            long denom = Math.max(1L, memberRepository.countByOrganizationId(orgId));
            readRate = Math.min(100.0, OrganizationAccessGuard.round1((readCount * 100.0) / denom));
        }
        return toDTO(ann, true, readCount, readRate);
    }

    private boolean isVisibleToMember(ClubAnnouncement a, OrganizationMember viewerMember, boolean isStaff,
                                      Long orgId, LocalDateTime now, Boolean[] cachedAtRisk) {
        if (isStaff) {
            return true;
        }
        if (a.getExpiresAt() != null && a.getExpiresAt().isBefore(now)) {
            return false;
        }
        String scope = a.getAudienceScope() != null ? a.getAudienceScope() : "ALL";
        if ("DEPARTMENT".equalsIgnoreCase(scope)) {
            return viewerMember.getDepartment() != null && a.getTargetDepartment() != null
                    && viewerMember.getDepartment().trim().equalsIgnoreCase(a.getTargetDepartment().trim());
        }
        if ("COACH_CLIENTS".equalsIgnoreCase(scope)) {
            return a.getTargetCoach() != null && viewerMember.getAssignedCoach() != null
                    && viewerMember.getAssignedCoach().getId().equals(a.getTargetCoach().getId());
        }
        if ("AT_RISK".equalsIgnoreCase(scope)) {
            if (cachedAtRisk[0] == null) {
                cachedAtRisk[0] = isViewerAtRisk(orgId, viewerMember, now);
            }
            return Boolean.TRUE.equals(cachedAtRisk[0]);
        }
        return true;
    }

    private boolean isViewerAtRisk(Long orgId, OrganizationMember viewer, LocalDateTime now) {
        Long uid = viewer.getUser().getId();
        LocalDateTime thirtyDaysAgo = now.minusDays(30);
        long workouts30d = 0;
        LocalDateTime lastW = null;
        List<Object[]> wRows = workoutRepository.summarizeFinishedByUsersSince(List.of(uid), thirtyDaysAgo);
        if (!wRows.isEmpty()) {
            workouts30d = ((Number) wRows.get(0)[1]).longValue();
            lastW = (LocalDateTime) wRows.get(0)[3];
        }
        if (lastW == null) {
            List<Object[]> lastEver = workoutRepository.findLastFinishedByUsers(List.of(uid));
            if (!lastEver.isEmpty()) {
                lastW = (LocalDateTime) lastEver.get(0)[1];
            }
        }
        long checkIns30d = 0;
        LocalDateTime lastCi = null;
        List<Object[]> ciRows = checkInRepository.summarizeSingleUserSince(orgId, uid, thirtyDaysAgo);
        if (!ciRows.isEmpty()) {
            lastCi = (LocalDateTime) ciRows.get(0)[1];
            checkIns30d = ((Number) ciRows.get(0)[2]).longValue();
        }
        if (lastCi == null) {
            lastCi = checkInRepository.findLastCheckInEver(orgId, uid);
        }
        LocalDateTime lastActivity = (lastW != null && (lastCi == null || lastW.isAfter(lastCi))) ? lastW : lastCi;
        int daysInactive = lastActivity != null
                ? (int) Math.max(0, Duration.between(lastActivity, now).toDays())
                : (int) Math.max(0, Duration.between(viewer.getJoinedAt(), now).toDays());
        return OrganizationService.evaluateChurnRisk(viewer, daysInactive, workouts30d + checkIns30d, now).score() >= 50;
    }

    private void publishPublicEventAfterCommit(Long orgId, String eventType, String summary, Long targetId) {
        OrgLiveEventDTO event = OrgLiveEventDTO.builder()
                .organizationId(orgId)
                .eventType(eventType)
                .summary(summary)
                .targetId(targetId)
                .occurredAt(LocalDateTime.now())
                .build();
        Runnable send = () -> messagingTemplate.convertAndSend("/topic/org/" + orgId + "/public", event);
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

    public static ClubAnnouncementDTO toDTO(ClubAnnouncement a, Boolean readByMe, Long readCount, Double readRatePct) {
        return ClubAnnouncementDTO.builder()
                .id(a.getId())
                .title(a.getTitle())
                .content(a.getContent())
                .category(a.getCategory())
                .pinned(Boolean.TRUE.equals(a.getPinned()))
                .audienceScope(a.getAudienceScope() != null ? a.getAudienceScope() : "ALL")
                .targetDepartment(a.getTargetDepartment())
                .targetCoachUserId(a.getTargetCoach() != null ? a.getTargetCoach().getId() : null)
                .priority(a.getPriority() != null ? a.getPriority() : "NORMAL")
                .expiresAt(a.getExpiresAt())
                .authorName(OrganizationAccessGuard.displayName(a.getAuthor()))
                .createdAt(a.getCreatedAt())
                .updatedAt(a.getUpdatedAt())
                .readByMe(readByMe)
                .readCount(readCount)
                .readRatePct(readRatePct)
                .build();
    }
}
