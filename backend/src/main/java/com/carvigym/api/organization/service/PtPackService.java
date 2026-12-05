package com.carvigym.api.organization.service;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.organization.dto.*;
import com.carvigym.api.organization.entity.*;
import com.carvigym.api.organization.repository.*;
import com.carvigym.api.user.entity.User;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.DayOfWeek;
import java.time.Duration;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.temporal.TemporalAdjusters;
import java.util.*;

@Service
@RequiredArgsConstructor
public class PtPackService {

    private final OrganizationAccessGuard accessGuard;
    private final OrganizationMemberRepository memberRepository;
    private final PtSessionPackRepository packRepository;
    private final PtCreditTransactionRepository txRepository;
    private final GymCheckInRepository checkInRepository;
    private final GymClassBookingRepository bookingRepository;
    private final OrganizationAuditService auditService;

    @Transactional
    public PtSessionPackDTO createPack(User actor, Long orgId, CreatePtPackRequest req, String ipAddress) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.PT_SESSION_PACKS);

        OrganizationMember target = memberRepository.findByOrganizationIdAndUserIdForUpdate(orgId, req.getUserId())
                .filter(m -> m.getMembershipStatus() != MembershipStatus.LEFT)
                .orElseThrow(() -> new ResourceNotFoundException("Socio no encontrado en esta organización."));
        if (target.getRole() != OrganizationRole.MEMBER) {
            throw new ForbiddenException("Solo se pueden asignar bonos PT a socios estándar del club.");
        }
        if (!target.getMembershipStatus().canCheckIn()) {
            throw new ForbiddenException("La membresía del socio debe estar activa o en prueba para emitir un bono PT.");
        }
        if (!staff.getRole().canManageBillingAndSettings()
                && target.getAssignedCoach() != null
                && !target.getAssignedCoach().getId().equals(actor.getId())) {
            throw new ForbiddenException("Solo dirección o el entrenador asignado pueden emitir bonos PT para este socio.");
        }

        User coach = null;
        if (req.getCoachUserId() != null) {
            coach = memberRepository.findByOrganizationIdAndUserId(orgId, req.getCoachUserId())
                    .filter(m -> m.getRole().canManageOperations() && m.getMembershipStatus().isStaffOperational())
                    .map(OrganizationMember::getUser)
                    .orElseThrow(() -> new BadRequestException("El entrenador indicado no es personal activo de este club."));
        } else if (target.getAssignedCoach() != null) {
            coach = target.getAssignedCoach();
        }

        if (req.getExpiresAt() != null && req.getExpiresAt().isBefore(LocalDate.now())) {
            throw new BadRequestException("La fecha de caducidad del bono no puede ser anterior a hoy.");
        }

        LocalDateTime now = LocalDateTime.now();
        PtSessionPack pack = PtSessionPack.builder()
                .organization(org)
                .user(target.getUser())
                .coach(coach)
                .packName(req.getPackName().trim())
                .totalCredits(req.getTotalCredits())
                .remainingCredits(req.getTotalCredits())
                .priceEur(req.getPriceEur())
                .expiresAt(req.getExpiresAt())
                .status("ACTIVE")
                .notes(OrganizationAccessGuard.trimOrNull(req.getNotes()))
                .createdBy(actor)
                .createdAt(now)
                .updatedAt(now)
                .build();
        pack = packRepository.saveAndFlush(pack);

        int newTotalBalance = syncMemberPtCredits(orgId, target);
        txRepository.save(PtCreditTransaction.builder()
                .organization(org)
                .pack(pack)
                .user(target.getUser())
                .deltaCredits(req.getTotalCredits())
                .balanceAfter(newTotalBalance)
                .transactionType("PURCHASE")
                .reason("Alta de bono: " + pack.getPackName())
                .actor(actor)
                .createdAt(now)
                .build());

        auditService.record(org, actor, "PT_PACK_CREATED", "PT_PACK", pack.getId(),
                "Creado bono \"" + pack.getPackName() + "\" (" + pack.getTotalCredits() + " sesiones, "
                        + pack.getPriceEur() + " €) para " + OrganizationAccessGuard.displayName(target.getUser()),
                Map.of("userId", target.getUser().getId(), "totalCredits", pack.getTotalCredits(),
                        "priceEur", pack.getPriceEur()),
                ipAddress);

        return toPackDTO(pack, staff.getRole().canManageBillingAndSettings());
    }

    @Transactional(readOnly = true)
    public List<PtSessionPackDTO> listPacks(User actor, Long orgId, Long userIdFilter) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        accessGuard.requireFeature(staff.getOrganization(), OrganizationFeature.PT_SESSION_PACKS);
        boolean canSeePrice = staff.getRole().canManageBillingAndSettings();

        List<PtSessionPack> packs = userIdFilter != null
                ? packRepository.findByOrganizationIdAndUserIdOrderByCreatedAtDesc(orgId, userIdFilter)
                : packRepository.findByOrganizationIdOrderByCreatedAtDesc(orgId);
        return packs.stream().map(p -> toPackDTO(p, canSeePrice)).toList();
    }

    @Transactional(readOnly = true)
    public PtCreditTransactionDTO.MyPtPacksResponse getMyPacks(User actor, Long orgId) {
        OrganizationMember member = accessGuard.requireMember(orgId, actor.getId());
        List<PtSessionPack> packs = packRepository.findByOrganizationIdAndUserIdOrderByCreatedAtDesc(orgId, actor.getId());
        int totalRemaining = packs.stream()
                .filter(p -> "ACTIVE".equals(p.getStatus()) && !isExpired(p))
                .mapToInt(PtSessionPack::getRemainingCredits)
                .sum();
        List<PtCreditTransactionDTO> txs = txRepository
                .findTop20ByOrganizationIdAndUserIdOrderByCreatedAtDesc(orgId, actor.getId()).stream()
                .map(PtPackService::toTxDTO)
                .toList();
        return PtCreditTransactionDTO.MyPtPacksResponse.builder()
                .organizationId(orgId)
                .totalRemainingCredits(totalRemaining)
                .packs(packs.stream().map(p -> toPackDTO(p, true)).toList())
                .recentTransactions(txs)
                .build();
    }

    @Transactional
    public PtSessionPackDTO consumeCredits(User actor, Long orgId, Long packId,
                                           ConsumePtCreditRequest req, String ipAddress) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.PT_SESSION_PACKS);

        PtSessionPack pack = packRepository.findByIdAndOrganizationIdForUpdate(packId, orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Bono PT no encontrado."));
        OrganizationMember target = memberRepository.findByOrganizationIdAndUserIdForUpdate(orgId, pack.getUser().getId())
                .orElseThrow(() -> new ResourceNotFoundException("Socio no encontrado en esta organización."));

        if (!staff.getRole().canManageBillingAndSettings()) {
            boolean isPackCoach = pack.getCoach() != null && pack.getCoach().getId().equals(actor.getId());
            boolean isAssignedCoach = target.getAssignedCoach() != null && target.getAssignedCoach().getId().equals(actor.getId());
            boolean bothUnassigned = pack.getCoach() == null && target.getAssignedCoach() == null;
            if (!isPackCoach && !isAssignedCoach && !bothUnassigned) {
                throw new ForbiddenException("Solo dirección o el entrenador asignado pueden descontar sesiones de este bono.");
            }
        }

        if (isExpired(pack)) {
            pack.setStatus("EXPIRED");
            pack.setUpdatedAt(LocalDateTime.now());
            packRepository.save(pack);
            syncMemberPtCredits(orgId, target);
            throw new BadRequestException("Este bono PT ha caducado.");
        }
        if (!"ACTIVE".equals(pack.getStatus())) {
            throw new BadRequestException("Este bono PT no está activo (" + pack.getStatus() + ").");
        }

        int creditsToConsume = req != null && req.getCredits() != null ? req.getCredits() : 1;
        if (creditsToConsume <= 0) {
            throw new BadRequestException("Debes descontar al menos 1 sesión.");
        }
        if (pack.getRemainingCredits() < creditsToConsume) {
            throw new BadRequestException("Créditos insuficientes en el bono (restantes: " + pack.getRemainingCredits() + ").");
        }

        LocalDateTime now = LocalDateTime.now();
        int nextRemaining = pack.getRemainingCredits() - creditsToConsume;
        pack.setRemainingCredits(nextRemaining);
        if (nextRemaining == 0) {
            pack.setStatus("DEPLETED");
        }
        pack.setUpdatedAt(now);
        packRepository.saveAndFlush(pack);

        target.setLastCoachCheckinAt(now);
        int newTotalBalance = syncMemberPtCredits(orgId, target);

        String reason = req != null ? OrganizationAccessGuard.trimOrNull(req.getReason()) : null;
        txRepository.save(PtCreditTransaction.builder()
                .organization(org)
                .pack(pack)
                .user(pack.getUser())
                .deltaCredits(-creditsToConsume)
                .balanceAfter(newTotalBalance)
                .transactionType("CONSUME")
                .reason(reason != null ? reason : "Sesión PT completada")
                .actor(actor)
                .createdAt(now)
                .build());

        auditService.record(org, actor, "PT_CREDIT_CONSUMED", "PT_PACK", pack.getId(),
                "Consumidas " + creditsToConsume + " sesiones del bono \"" + pack.getPackName()
                        + "\" (quedan " + nextRemaining + ")",
                Map.of("userId", pack.getUser().getId(), "consumed", creditsToConsume, "remaining", nextRemaining),
                ipAddress);

        return toPackDTO(pack, staff.getRole().canManageBillingAndSettings());
    }

    @Transactional
    public PtSessionPackDTO adjustCredits(User actor, Long orgId, Long packId,
                                          AdjustPtCreditRequest req, String ipAddress) {
        OrganizationMember admin = accessGuard.requireAdmin(orgId, actor.getId());
        Organization org = admin.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.PT_SESSION_PACKS);

        if (req.getDeltaCredits() == 0) {
            throw new BadRequestException("El ajuste de créditos debe ser distinto de cero.");
        }

        PtSessionPack pack = packRepository.findByIdAndOrganizationIdForUpdate(packId, orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Bono PT no encontrado."));
        OrganizationMember target = memberRepository.findByOrganizationIdAndUserIdForUpdate(orgId, pack.getUser().getId())
                .orElseThrow(() -> new ResourceNotFoundException("Socio no encontrado en esta organización."));

        int nextRemaining = pack.getRemainingCredits() + req.getDeltaCredits();
        if (nextRemaining < 0) {
            throw new BadRequestException("El saldo del bono no puede ser negativo (actual: " + pack.getRemainingCredits() + ").");
        }

        LocalDateTime now = LocalDateTime.now();
        pack.setRemainingCredits(nextRemaining);
        if (nextRemaining > pack.getTotalCredits()) {
            pack.setTotalCredits(nextRemaining);
        }
        if (nextRemaining == 0) {
            pack.setStatus("DEPLETED");
        } else if (!isExpired(pack)) {
            pack.setStatus("ACTIVE");
        }
        pack.setUpdatedAt(now);
        packRepository.saveAndFlush(pack);

        int newTotalBalance = syncMemberPtCredits(orgId, target);
        txRepository.save(PtCreditTransaction.builder()
                .organization(org)
                .pack(pack)
                .user(pack.getUser())
                .deltaCredits(req.getDeltaCredits())
                .balanceAfter(newTotalBalance)
                .transactionType("ADJUST")
                .reason(req.getReason().trim())
                .actor(actor)
                .createdAt(now)
                .build());

        auditService.record(org, actor, "PT_CREDIT_ADJUSTED", "PT_PACK", pack.getId(),
                "Ajuste manual de " + (req.getDeltaCredits() > 0 ? "+" : "") + req.getDeltaCredits()
                        + " sesiones en \"" + pack.getPackName() + "\" (" + req.getReason().trim() + ")",
                Map.of("userId", pack.getUser().getId(), "delta", req.getDeltaCredits(), "remaining", nextRemaining),
                ipAddress);

        return toPackDTO(pack, true);
    }

    @Transactional(readOnly = true)
    public PtRevenueForecastDTO getRevenueForecast(User actor, Long orgId) {
        OrganizationMember admin = accessGuard.requireAdmin(orgId, actor.getId());
        Organization org = admin.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.PT_SESSION_PACKS);

        List<PtSessionPack> allPacks = packRepository.findByOrganizationIdOrderByCreatedAtDesc(orgId);
        long activePacks = 0;
        long totalRemaining = 0;
        double deferredRevenue = 0.0;
        double totalPriceAll = 0.0;
        long totalCreditsAll = 0;
        List<PtRevenueForecastDTO.LowBalanceUpsellDTO> upsells = new ArrayList<>();

        for (PtSessionPack p : allPacks) {
            if (p.getTotalCredits() > 0) {
                totalPriceAll += p.getPriceEur();
                totalCreditsAll += p.getTotalCredits();
            }
            if ("ACTIVE".equals(p.getStatus()) && !isExpired(p)) {
                activePacks++;
                totalRemaining += p.getRemainingCredits();
                double perSession = p.getTotalCredits() > 0 ? (p.getPriceEur() / p.getTotalCredits()) : 0.0;
                deferredRevenue += perSession * p.getRemainingCredits();
                if (p.getRemainingCredits() <= 2) {
                    upsells.add(PtRevenueForecastDTO.LowBalanceUpsellDTO.builder()
                            .packId(p.getId())
                            .userId(p.getUser().getId())
                            .memberName(OrganizationAccessGuard.displayName(p.getUser()))
                            .packName(p.getPackName())
                            .remainingCredits(p.getRemainingCredits())
                            .totalCredits(p.getTotalCredits())
                            .expiresAt(p.getExpiresAt())
                            .coachName(p.getCoach() != null ? OrganizationAccessGuard.displayName(p.getCoach()) : null)
                            .build());
                }
            }
        }

        List<PtCreditTransaction> consumed30d = txRepository
                .findByOrganizationIdAndTransactionTypeAndCreatedAtAfter(orgId, "CONSUME", LocalDateTime.now().minusDays(30));
        long sessionsConsumed30d = 0;
        double recognized30d = 0.0;
        for (PtCreditTransaction tx : consumed30d) {
            int qty = Math.abs(tx.getDeltaCredits());
            sessionsConsumed30d += qty;
            PtSessionPack p = tx.getPack();
            if (p != null && p.getTotalCredits() > 0) {
                recognized30d += qty * (p.getPriceEur() / p.getTotalCredits());
            }
        }

        double avgPricePerSession = totalCreditsAll > 0
                ? OrganizationAccessGuard.round1(totalPriceAll / totalCreditsAll) : 0.0;

        upsells.sort(Comparator.comparingInt(PtRevenueForecastDTO.LowBalanceUpsellDTO::getRemainingCredits));

        return PtRevenueForecastDTO.builder()
                .organizationId(orgId)
                .activePacksCount(activePacks)
                .totalRemainingCredits(totalRemaining)
                .sessionsConsumed30d(sessionsConsumed30d)
                .deferredRevenueEur(OrganizationAccessGuard.round1(deferredRevenue))
                .recognizedRevenue30dEur(OrganizationAccessGuard.round1(recognized30d))
                .avgRevenuePerSessionEur(avgPricePerSession)
                .lowBalanceUpsellCandidates(upsells)
                .build();
    }

    @Transactional(readOnly = true)
    public MemberCheckInAnalyticsDTO getMemberCheckInAnalytics(User actor, Long orgId, Long memberUserId) {
        if (actor.getId().equals(memberUserId)) {
            accessGuard.requireMember(orgId, actor.getId());
        } else {
            OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
            OrganizationMember target = memberRepository.findByOrganizationIdAndUserId(orgId, memberUserId)
                    .filter(m -> m.getMembershipStatus() != MembershipStatus.LEFT)
                    .orElseThrow(() -> new ResourceNotFoundException("Socio no encontrado en esta organización."));
            if (!staff.getRole().canManageBillingAndSettings()
                    && (target.getAssignedCoach() == null || !target.getAssignedCoach().getId().equals(actor.getId()))) {
                throw new ForbiddenException("Solo dirección o el entrenador asignado pueden consultar la analítica de este socio.");
            }
        }
        return buildCheckInAnalytics(orgId, memberUserId);
    }

    @Transactional(readOnly = true)
    public MemberCheckInAnalyticsDTO buildCheckInAnalytics(Long orgId, Long userId) {
        LocalDateTime now = LocalDateTime.now();
        LocalDateTime since90d = now.minusDays(90);

        List<GymCheckIn> checkIns = checkInRepository
                .findByOrganizationIdAndUserIdAndCheckedInAtAfterOrderByCheckedInAtDesc(orgId, userId, since90d);

        long totalDurationMin = 0;
        int durationSamples = 0;
        int[] slotCounts = new int[4]; // Mañana, Mediodía, Tarde, Noche
        LocalDate currentWeekMonday = LocalDate.now().with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY));
        Map<LocalDate, Long> weekBuckets = new LinkedHashMap<>();
        for (int w = 7; w >= 0; w--) {
            weekBuckets.put(currentWeekMonday.minusWeeks(w), 0L);
        }

        List<MemberCheckInAnalyticsDTO.CheckInTimelineEntry> timeline = new ArrayList<>();
        for (GymCheckIn c : checkIns) {
            Integer dur = null;
            if (c.getCheckedOutAt() != null && !c.getCheckedOutAt().isBefore(c.getCheckedInAt())) {
                long mins = Duration.between(c.getCheckedInAt(), c.getCheckedOutAt()).toMinutes();
                if (mins > 0 && mins <= 360) {
                    dur = (int) mins;
                    totalDurationMin += mins;
                    durationSamples++;
                }
            }
            int hour = c.getCheckedInAt().getHour();
            if (hour < 12) slotCounts[0]++;
            else if (hour < 16) slotCounts[1]++;
            else if (hour < 20) slotCounts[2]++;
            else slotCounts[3]++;

            LocalDate wk = c.getCheckedInAt().toLocalDate().with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY));
            if (weekBuckets.containsKey(wk)) {
                weekBuckets.merge(wk, 1L, Long::sum);
            }

            if (timeline.size() < 30) {
                timeline.add(MemberCheckInAnalyticsDTO.CheckInTimelineEntry.builder()
                        .id(c.getId())
                        .method(c.getMethod())
                        .checkedInAt(c.getCheckedInAt())
                        .checkedOutAt(c.getCheckedOutAt())
                        .durationMinutes(dur)
                        .build());
            }
        }

        String[] slotNames = {"Mañana (06-12h)", "Mediodía (12-16h)", "Tarde (16-20h)", "Noche (20-24h)"};
        String preferredSlot = null;
        int bestSlotCount = 0;
        for (int i = 0; i < slotCounts.length; i++) {
            if (slotCounts[i] > bestSlotCount) {
                bestSlotCount = slotCounts[i];
                preferredSlot = slotNames[i];
            }
        }

        List<GymClassBooking> bookings90d = bookingRepository
                .findByOrganizationIdAndUserIdAndBookedAtAfter(orgId, userId, since90d);
        long attended = 0;
        long noShow = 0;
        for (GymClassBooking b : bookings90d) {
            if (b.getStatus() == BookingStatus.ATTENDED) attended++;
            else if (b.getStatus() == BookingStatus.NO_SHOW) noShow++;
        }
        Double attendanceRate = (attended + noShow) > 0
                ? OrganizationAccessGuard.round1((attended * 100.0) / (attended + noShow))
                : null;

        List<MemberCheckInAnalyticsDTO.WeeklyTrendPoint> trend = weekBuckets.entrySet().stream()
                .map(e -> MemberCheckInAnalyticsDTO.WeeklyTrendPoint.builder()
                        .weekStart(e.getKey())
                        .checkIns(e.getValue())
                        .build())
                .toList();

        return MemberCheckInAnalyticsDTO.builder()
                .organizationId(orgId)
                .userId(userId)
                .totalCheckIns90d(checkIns.size())
                .avgWeeklyCheckIns(OrganizationAccessGuard.round1(checkIns.size() / 12.85))
                .avgSessionDurationMinutes(durationSamples > 0 ? (int) Math.round((double) totalDurationMin / durationSamples) : null)
                .preferredTimeSlot(preferredSlot)
                .classesAttended90d(attended)
                .classesNoShow90d(noShow)
                .classAttendanceRatePct(attendanceRate)
                .weeklyTrend8w(trend)
                .recentTimeline(timeline)
                .build();
    }

    @Transactional(readOnly = true)
    public List<PtSessionPackDTO> getActivePacksForClient(Long orgId, Long userId, boolean canSeePrice) {
        return packRepository.findByOrganizationIdAndUserIdOrderByCreatedAtDesc(orgId, userId).stream()
                .filter(p -> "ACTIVE".equals(p.getStatus()) && !isExpired(p))
                .map(p -> toPackDTO(p, canSeePrice))
                .toList();
    }

    private int syncMemberPtCredits(Long orgId, OrganizationMember member) {
        int remaining = packRepository.sumActiveRemainingCredits(orgId, member.getUser().getId(), LocalDate.now());
        member.setPtCreditsRemaining(remaining);
        memberRepository.save(member);
        return remaining;
    }

    private static boolean isExpired(PtSessionPack pack) {
        return pack.getExpiresAt() != null && pack.getExpiresAt().isBefore(LocalDate.now());
    }

    public static PtSessionPackDTO toPackDTO(PtSessionPack p, boolean includePrice) {
        int consumed = Math.max(0, p.getTotalCredits() - p.getRemainingCredits());
        Double perSession = includePrice && p.getTotalCredits() > 0
                ? OrganizationAccessGuard.round1(p.getPriceEur() / p.getTotalCredits())
                : null;
        return PtSessionPackDTO.builder()
                .id(p.getId())
                .organizationId(p.getOrganization().getId())
                .userId(p.getUser().getId())
                .memberName(OrganizationAccessGuard.displayName(p.getUser()))
                .coachUserId(p.getCoach() != null ? p.getCoach().getId() : null)
                .coachName(p.getCoach() != null ? OrganizationAccessGuard.displayName(p.getCoach()) : null)
                .packName(p.getPackName())
                .totalCredits(p.getTotalCredits())
                .remainingCredits(p.getRemainingCredits())
                .consumedCredits(consumed)
                .priceEur(includePrice ? p.getPriceEur() : null)
                .pricePerSessionEur(perSession)
                .expiresAt(p.getExpiresAt())
                .status(isExpired(p) && "ACTIVE".equals(p.getStatus()) ? "EXPIRED" : p.getStatus())
                .notes(p.getNotes())
                .createdAt(p.getCreatedAt())
                .updatedAt(p.getUpdatedAt())
                .build();
    }

    private static PtCreditTransactionDTO toTxDTO(PtCreditTransaction tx) {
        return PtCreditTransactionDTO.builder()
                .id(tx.getId())
                .packId(tx.getPack() != null ? tx.getPack().getId() : null)
                .packName(tx.getPack() != null ? tx.getPack().getPackName() : null)
                .userId(tx.getUser().getId())
                .deltaCredits(tx.getDeltaCredits())
                .balanceAfter(tx.getBalanceAfter())
                .transactionType(tx.getTransactionType())
                .reason(tx.getReason())
                .actorUserId(tx.getActor() != null ? tx.getActor().getId() : null)
                .actorName(tx.getActor() != null ? OrganizationAccessGuard.displayName(tx.getActor()) : "Sistema")
                .createdAt(tx.getCreatedAt())
                .build();
    }
}
