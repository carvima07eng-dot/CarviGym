package com.carvigym.api.organization.service;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.organization.dto.*;
import com.carvigym.api.organization.entity.*;
import com.carvigym.api.organization.repository.ClubWaiverTemplateRepository;
import com.carvigym.api.organization.repository.MemberWaiverAcceptanceRepository;
import com.carvigym.api.organization.repository.OrganizationMemberRepository;
import com.carvigym.api.organization.repository.OrganizationRepository;
import com.carvigym.api.user.entity.User;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.LocalDateTime;
import java.util.*;

@Service
@RequiredArgsConstructor
public class OrganizationWaiverService {

    public static final List<WaiverTemplateDTO.ParqQuestionDTO> DEFAULT_PARQ_QUESTIONS = List.of(
            new WaiverTemplateDTO.ParqQuestionDTO("q1", "¿Algún médico te ha dicho alguna vez que tienes una afección cardíaca o hipertensión arterial?"),
            new WaiverTemplateDTO.ParqQuestionDTO("q2", "¿Sientes dolor en el pecho en reposo, durante tus actividades diarias o al realizar actividad física?"),
            new WaiverTemplateDTO.ParqQuestionDTO("q3", "¿Pierdes el equilibrio por mareos o has perdido el conocimiento en los últimos 12 meses?"),
            new WaiverTemplateDTO.ParqQuestionDTO("q4", "¿Te han diagnosticado alguna otra enfermedad crónica (distinta de cardiopatía o hipertensión)?"),
            new WaiverTemplateDTO.ParqQuestionDTO("q5", "¿Tomas actualmente medicación recetada para una enfermedad crónica?"),
            new WaiverTemplateDTO.ParqQuestionDTO("q6", "¿Tienes actualmente (o has tenido en los últimos 12 meses) algún problema óseo, articular o de tejidos blandos que pueda empeorar al entrenar?"),
            new WaiverTemplateDTO.ParqQuestionDTO("q7", "¿Algún médico te ha indicado que solo debes realizar actividad física bajo supervisión médica?")
    );

    private final OrganizationAccessGuard accessGuard;
    private final OrganizationRepository organizationRepository;
    private final OrganizationMemberRepository memberRepository;
    private final ClubWaiverTemplateRepository templateRepository;
    private final MemberWaiverAcceptanceRepository acceptanceRepository;
    private final OrganizationAuditService auditService;
    private final ObjectMapper objectMapper;

    @Transactional
    public WaiverTemplateDTO getCurrentWaiver(User actor, Long orgId) {
        OrganizationMember member = accessGuard.requireMember(orgId, actor.getId());
        Organization org = member.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.DIGITAL_WAIVER_BASIC);

        ClubWaiverTemplate template = getOrCreateActiveTemplate(org, actor);
        Optional<MemberWaiverAcceptance> latestOpt = acceptanceRepository
                .findFirstByOrganizationIdAndUserIdOrderByAcceptedAtDesc(orgId, actor.getId());
        boolean signedCurrent = latestOpt.isPresent()
                && Objects.equals(latestOpt.get().getTemplateVersion(), template.getVersionNumber());

        return toTemplateDTO(org, template, signedCurrent, latestOpt.map(this::toAcceptanceDTO).orElse(null));
    }

    @Transactional
    public WaiverTemplateDTO updateTemplate(User actor, Long orgId, UpdateWaiverTemplateRequest req, String ipAddress) {
        Organization org = organizationRepository.findByIdForUpdate(orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Organización no encontrada"));
        accessGuard.requireAdmin(orgId, actor.getId());
        accessGuard.requireFeature(org, OrganizationFeature.DIGITAL_WAIVER_CUSTOM);

        int nextVersion = templateRepository.findMaxVersionNumber(orgId) + 1;
        templateRepository.deactivateAllForOrganization(orgId);

        LocalDateTime now = LocalDateTime.now();
        ClubWaiverTemplate template = ClubWaiverTemplate.builder()
                .organization(org)
                .title(req.getTitle().trim())
                .versionNumber(nextVersion)
                .legalBody(req.getLegalBody().trim())
                .requireParq(!Boolean.FALSE.equals(req.getRequireParq()))
                .requireEmergencyContact(!Boolean.FALSE.equals(req.getRequireEmergencyContact()))
                .active(true)
                .createdBy(actor)
                .createdAt(now)
                .updatedAt(now)
                .build();
        template = templateRepository.save(template);

        if (req.getRequireWaiverForAccess() != null) {
            org.setRequireWaiverForAccess(req.getRequireWaiverForAccess());
            org.setUpdatedAt(now);
            organizationRepository.save(org);
        }

        auditService.record(org, actor, "WAIVER_TEMPLATE_UPDATED", "WAIVER_TEMPLATE", template.getId(),
                "Publicada versión v" + nextVersion + " de exención digital: " + template.getTitle(),
                Map.of("versionNumber", nextVersion, "requireParq", template.getRequireParq(),
                        "requireWaiverForAccess", Boolean.TRUE.equals(org.getRequireWaiverForAccess())),
                ipAddress);

        return toTemplateDTO(org, template, false, null);
    }

    @Transactional
    public WaiverAcceptanceDTO acceptWaiver(User actor, Long orgId, AcceptWaiverRequest req, String ipAddress) {
        OrganizationMember member = accessGuard.requireMember(orgId, actor.getId());
        Organization org = member.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.DIGITAL_WAIVER_BASIC);

        ClubWaiverTemplate template = getOrCreateActiveTemplate(org, actor);

        String iceName = OrganizationAccessGuard.trimOrNull(req.getEmergencyContactName());
        String icePhone = OrganizationAccessGuard.trimOrNull(req.getEmergencyContactPhone());
        String iceRelation = OrganizationAccessGuard.trimOrNull(req.getEmergencyContactRelation());
        if (Boolean.TRUE.equals(template.getRequireEmergencyContact())
                && (iceName == null || icePhone == null)) {
            throw new BadRequestException("Debes indicar el nombre y teléfono de tu contacto de emergencia (ICE).");
        }

        Map<String, Boolean> answers = new LinkedHashMap<>();
        if (req.getParqAnswers() != null) {
            if (req.getParqAnswers().size() > 20) {
                throw new BadRequestException("El cuestionario PAR-Q+ no puede superar las 20 respuestas.");
            }
            for (Map.Entry<String, Boolean> entry : req.getParqAnswers().entrySet()) {
                if (entry.getKey() == null || entry.getKey().isBlank()) continue;
                String cleanKey = OrganizationAccessGuard.clamp(entry.getKey().trim(), 32);
                answers.put(cleanKey, Boolean.TRUE.equals(entry.getValue()));
            }
        }
        if (Boolean.TRUE.equals(template.getRequireParq()) && answers.isEmpty()) {
            throw new BadRequestException("Debes completar el cuestionario de salud PAR-Q+ antes de firmar.");
        }

        boolean parqFlagged = answers.values().stream().anyMatch(Boolean.TRUE::equals);
        String clearanceStatus = parqFlagged ? "MEDICAL_REVIEW_REQUIRED" : "CLEARED";
        String sha256 = sha256Hex(template.getLegalBody());

        String payloadJson;
        try {
            payloadJson = objectMapper.writeValueAsString(Map.of("legalBodySha256", sha256, "answers", answers));
            if (payloadJson.length() > 2000) {
                payloadJson = objectMapper.writeValueAsString(Map.of("legalBodySha256", sha256, "parqFlagged", parqFlagged));
            }
        } catch (Exception e) {
            payloadJson = "{\"legalBodySha256\":\"" + sha256 + "\"}";
        }

        LocalDateTime now = LocalDateTime.now();
        MemberWaiverAcceptance acceptance = MemberWaiverAcceptance.builder()
                .organization(org)
                .waiverTemplate(template)
                .user(actor)
                .templateVersion(template.getVersionNumber())
                .signedFullName(req.getSignedFullName().trim())
                .parqAnswersJson(payloadJson)
                .parqFlagged(parqFlagged)
                .clearanceStatus(clearanceStatus)
                .emergencyContactName(iceName)
                .emergencyContactPhone(icePhone)
                .emergencyContactRelation(iceRelation)
                .ipAddress(OrganizationAccessGuard.clamp(OrganizationAccessGuard.trimOrNull(ipAddress), 64))
                .acceptedAt(now)
                .build();
        acceptance = acceptanceRepository.save(acceptance);

        member.setParqClearanceStatus(clearanceStatus);
        member.setEmergencyContactName(iceName);
        member.setEmergencyContactPhone(icePhone);
        member.setEmergencyContactRelation(iceRelation);
        memberRepository.save(member);

        auditService.record(org, actor, "WAIVER_ACCEPTED", "MEMBER", actor.getId(),
                OrganizationAccessGuard.displayName(actor) + " firmó exención v" + template.getVersionNumber()
                        + " (" + clearanceStatus + ")",
                Map.of("templateVersion", template.getVersionNumber(), "parqFlagged", parqFlagged,
                        "clearanceStatus", clearanceStatus, "sha256", sha256),
                ipAddress);

        return toAcceptanceDTO(acceptance);
    }

    @Transactional
    public WaiverComplianceDTO getCompliance(User actor, Long orgId) {
        OrganizationMember staff = accessGuard.requireStaff(orgId, actor.getId());
        Organization org = staff.getOrganization();
        accessGuard.requireFeature(org, OrganizationFeature.DIGITAL_WAIVER_BASIC);

        ClubWaiverTemplate currentTemplate = getOrCreateActiveTemplate(org, actor);
        int currentVersion = currentTemplate.getVersionNumber();

        List<OrganizationMember> members = memberRepository.findByOrganizationIdOrderByJoinedAtAsc(orgId);
        List<MemberWaiverAcceptance> acceptances = acceptanceRepository.findByOrganizationIdOrderByAcceptedAtDesc(orgId);
        Map<Long, MemberWaiverAcceptance> latestByUser = new HashMap<>();
        for (MemberWaiverAcceptance a : acceptances) {
            latestByUser.putIfAbsent(a.getUser().getId(), a);
        }

        long signedCurrent = 0;
        long medicalReview = 0;
        long cleared = 0;
        List<WaiverComplianceDTO.MemberWaiverStatusDTO> rows = new ArrayList<>(members.size());

        for (OrganizationMember m : members) {
            Long uid = m.getUser().getId();
            MemberWaiverAcceptance latest = latestByUser.get(uid);
            boolean isCurrent = latest != null && Objects.equals(latest.getTemplateVersion(), currentVersion);
            String effectiveClearance = m.getParqClearanceStatus() != null
                    ? m.getParqClearanceStatus()
                    : (latest != null ? latest.getClearanceStatus() : "PENDING");

            if (isCurrent) signedCurrent++;
            if ("MEDICAL_REVIEW_REQUIRED".equals(effectiveClearance)) medicalReview++;
            if (isCurrent && "CLEARED".equals(effectiveClearance)) cleared++;

            rows.add(WaiverComplianceDTO.MemberWaiverStatusDTO.builder()
                    .userId(uid)
                    .username(m.getUser().getUsername())
                    .displayName(OrganizationAccessGuard.displayName(m.getUser()))
                    .role(m.getRole().name())
                    .membershipStatus(m.getMembershipStatus().name())
                    .signedCurrentVersion(isCurrent)
                    .signedVersionNumber(latest != null ? latest.getTemplateVersion() : null)
                    .parqFlagged(latest != null && Boolean.TRUE.equals(latest.getParqFlagged()))
                    .clearanceStatus(effectiveClearance)
                    .emergencyContactName(m.getEmergencyContactName() != null
                            ? m.getEmergencyContactName() : (latest != null ? latest.getEmergencyContactName() : null))
                    .emergencyContactPhone(m.getEmergencyContactPhone() != null
                            ? m.getEmergencyContactPhone() : (latest != null ? latest.getEmergencyContactPhone() : null))
                    .emergencyContactRelation(m.getEmergencyContactRelation() != null
                            ? m.getEmergencyContactRelation() : (latest != null ? latest.getEmergencyContactRelation() : null))
                    .acceptedAt(latest != null ? latest.getAcceptedAt() : null)
                    .build());
        }

        long total = members.size();
        double pct = total == 0 ? 100.0 : OrganizationAccessGuard.round1((signedCurrent * 100.0) / total);

        return WaiverComplianceDTO.builder()
                .organizationId(orgId)
                .currentVersionNumber(currentVersion)
                .requireWaiverForAccess(Boolean.TRUE.equals(org.getRequireWaiverForAccess()))
                .totalMembers(total)
                .signedCurrentCount(signedCurrent)
                .pendingSignatureCount(Math.max(0, total - signedCurrent))
                .medicalReviewCount(medicalReview)
                .clearedCount(cleared)
                .compliancePct(pct)
                .members(rows)
                .build();
    }

    @Transactional
    public WaiverComplianceDTO.MemberWaiverStatusDTO updateMemberClearance(
            User actor, Long orgId, Long memberUserId, UpdateClearanceRequest req, String ipAddress) {
        Organization org = organizationRepository.findByIdForUpdate(orgId)
                .orElseThrow(() -> new ResourceNotFoundException("Organización no encontrada"));
        accessGuard.requireAdmin(orgId, actor.getId());

        OrganizationMember target = memberRepository.findByOrganizationIdAndUserId(orgId, memberUserId)
                .filter(m -> m.getMembershipStatus() != MembershipStatus.LEFT)
                .orElseThrow(() -> new ResourceNotFoundException("Miembro no encontrado en esta organización."));

        String prev = target.getParqClearanceStatus();
        String next = req.getClearanceStatus().trim().toUpperCase(Locale.ROOT);
        target.setParqClearanceStatus(next);
        memberRepository.save(target);

        Optional<MemberWaiverAcceptance> latestOpt = acceptanceRepository
                .findFirstByOrganizationIdAndUserIdOrderByAcceptedAtDesc(orgId, memberUserId);
        if (latestOpt.isPresent()) {
            MemberWaiverAcceptance latest = latestOpt.get();
            latest.setClearanceStatus(next);
            acceptanceRepository.save(latest);
        }

        String note = OrganizationAccessGuard.trimOrNull(req.getNote());
        auditService.record(org, actor, "WAIVER_CLEARANCE_UPDATED", "MEMBER", memberUserId,
                "Aptitud médica de " + OrganizationAccessGuard.displayName(target.getUser())
                        + " actualizada: " + prev + " -> " + next + (note != null ? " (" + note + ")" : ""),
                Map.of("previousStatus", prev != null ? prev : "UNKNOWN", "newStatus", next,
                        "note", note != null ? note : ""),
                ipAddress);

        ClubWaiverTemplate current = getOrCreateActiveTemplate(org, actor);
        MemberWaiverAcceptance latest = latestOpt.orElse(null);
        boolean isCurrent = latest != null && Objects.equals(latest.getTemplateVersion(), current.getVersionNumber());
        return WaiverComplianceDTO.MemberWaiverStatusDTO.builder()
                .userId(target.getUser().getId())
                .username(target.getUser().getUsername())
                .displayName(OrganizationAccessGuard.displayName(target.getUser()))
                .role(target.getRole().name())
                .membershipStatus(target.getMembershipStatus().name())
                .signedCurrentVersion(isCurrent)
                .signedVersionNumber(latest != null ? latest.getTemplateVersion() : null)
                .parqFlagged(latest != null && Boolean.TRUE.equals(latest.getParqFlagged()))
                .clearanceStatus(next)
                .emergencyContactName(target.getEmergencyContactName())
                .emergencyContactPhone(target.getEmergencyContactPhone())
                .emergencyContactRelation(target.getEmergencyContactRelation())
                .acceptedAt(latest != null ? latest.getAcceptedAt() : null)
                .build();
    }

    /**
     * Checks whether the target member has signed the current active club waiver and holds CLEARED status.
     */
    @Transactional(readOnly = true)
    public boolean hasValidWaiverClearance(Organization org, OrganizationMember member) {
        if (!Boolean.TRUE.equals(org.getRequireWaiverForAccess())) {
            return true;
        }
        if (member.getRole().canManageOperations()) {
            return true;
        }
        Optional<ClubWaiverTemplate> activeOpt = templateRepository
                .findFirstByOrganizationIdAndActiveTrueOrderByVersionNumberDesc(org.getId());
        if (activeOpt.isEmpty()) {
            return false;
        }
        Optional<MemberWaiverAcceptance> latestOpt = acceptanceRepository
                .findFirstByOrganizationIdAndUserIdOrderByAcceptedAtDesc(org.getId(), member.getUser().getId());
        if (latestOpt.isEmpty()) {
            return false;
        }
        MemberWaiverAcceptance latest = latestOpt.get();
        boolean versionMatches = Objects.equals(latest.getTemplateVersion(), activeOpt.get().getVersionNumber());
        String status = member.getParqClearanceStatus() != null
                ? member.getParqClearanceStatus() : latest.getClearanceStatus();
        return versionMatches && "CLEARED".equalsIgnoreCase(status);
    }

    @Transactional(readOnly = true)
    public Optional<MemberWaiverAcceptance> getLatestAcceptance(Long orgId, Long userId) {
        return acceptanceRepository.findFirstByOrganizationIdAndUserIdOrderByAcceptedAtDesc(orgId, userId);
    }

    private ClubWaiverTemplate getOrCreateActiveTemplate(Organization org, User creator) {
        Optional<ClubWaiverTemplate> existing = templateRepository
                .findFirstByOrganizationIdAndActiveTrueOrderByVersionNumberDesc(org.getId());
        if (existing.isPresent()) {
            return existing.get();
        }
        // Acquire org row lock before lazily seeding v1 so concurrent first requests never duplicate v1!
        Organization lockedOrg = organizationRepository.findByIdForUpdate(org.getId()).orElse(org);
        return templateRepository.findFirstByOrganizationIdAndActiveTrueOrderByVersionNumberDesc(lockedOrg.getId())
                .orElseGet(() -> {
                    LocalDateTime now = LocalDateTime.now();
                    String defaultBody = "EXENCIÓN DE RESPONSABILIDAD Y DECLARACIÓN DE APTITUD FÍSICA ("
                            + lockedOrg.getName() + ")\n\n"
                            + "1. Declaración de salud y aptitud: Declaro que me encuentro en condiciones físicas adecuadas para realizar actividad física, entrenamiento de fuerza, cardio y clases dirigidas en las instalaciones de "
                            + lockedOrg.getName() + ", y que las respuestas proporcionadas en el cuestionario PAR-Q+ son veraces.\n"
                            + "2. Normas de seguridad: Me comprometo a respetar las indicaciones del equipo técnico, utilizar el material de forma segura y comunicar cualquier lesión, mareo o molestia antes o durante el entrenamiento.\n"
                            + "3. Emergencias médicas: Autorizo al personal del club a contactar con la persona designada como contacto de emergencia (ICE) y a solicitar asistencia sanitaria urgente si fuese necesario.\n"
                            + "4. Protección de datos: Los datos de salud y contacto de emergencia se tratarán exclusivamente para garantizar mi seguridad y seguimiento deportivo dentro del club.";
                    return templateRepository.saveAndFlush(ClubWaiverTemplate.builder()
                            .organization(lockedOrg)
                            .title("Exención de Responsabilidad y Cuestionario PAR-Q+ · " + lockedOrg.getName())
                            .versionNumber(1)
                            .legalBody(defaultBody)
                            .requireParq(true)
                            .requireEmergencyContact(true)
                            .active(true)
                            .createdBy(creator)
                            .createdAt(now)
                            .updatedAt(now)
                            .build());
                });
    }

    private WaiverTemplateDTO toTemplateDTO(Organization org, ClubWaiverTemplate t,
                                            boolean signedCurrent, WaiverAcceptanceDTO myAcceptance) {
        return WaiverTemplateDTO.builder()
                .id(t.getId())
                .organizationId(org.getId())
                .title(t.getTitle())
                .versionNumber(t.getVersionNumber())
                .legalBody(t.getLegalBody())
                .legalBodySha256(sha256Hex(t.getLegalBody()))
                .requireParq(Boolean.TRUE.equals(t.getRequireParq()))
                .requireEmergencyContact(Boolean.TRUE.equals(t.getRequireEmergencyContact()))
                .requireWaiverForAccess(Boolean.TRUE.equals(org.getRequireWaiverForAccess()))
                .active(Boolean.TRUE.equals(t.getActive()))
                .parqQuestions(DEFAULT_PARQ_QUESTIONS)
                .mySignedCurrentVersion(signedCurrent)
                .myAcceptance(myAcceptance)
                .createdAt(t.getCreatedAt())
                .updatedAt(t.getUpdatedAt())
                .build();
    }

    private WaiverAcceptanceDTO toAcceptanceDTO(MemberWaiverAcceptance a) {
        String hash = null;
        if (a.getParqAnswersJson() != null) {
            try {
                JsonNode node = objectMapper.readTree(a.getParqAnswersJson());
                if (node.has("legalBodySha256")) {
                    hash = node.get("legalBodySha256").asText();
                }
            } catch (Exception ignored) {}
        }
        if (hash == null && a.getWaiverTemplate() != null) {
            hash = sha256Hex(a.getWaiverTemplate().getLegalBody());
        }
        return WaiverAcceptanceDTO.builder()
                .id(a.getId())
                .organizationId(a.getOrganization().getId())
                .userId(a.getUser().getId())
                .memberName(OrganizationAccessGuard.displayName(a.getUser()))
                .waiverTemplateId(a.getWaiverTemplate().getId())
                .templateVersion(a.getTemplateVersion())
                .signedFullName(a.getSignedFullName())
                .legalBodySha256(hash)
                .parqFlagged(Boolean.TRUE.equals(a.getParqFlagged()))
                .clearanceStatus(a.getClearanceStatus())
                .emergencyContactName(a.getEmergencyContactName())
                .emergencyContactPhone(a.getEmergencyContactPhone())
                .emergencyContactRelation(a.getEmergencyContactRelation())
                .acceptedAt(a.getAcceptedAt())
                .build();
    }

    public static String sha256Hex(String input) {
        try {
            MessageDigest md = MessageDigest.getInstance("SHA-256");
            byte[] digest = md.digest((input != null ? input : "").getBytes(StandardCharsets.UTF_8));
            StringBuilder hex = new StringBuilder(digest.length * 2);
            for (byte b : digest) {
                hex.append(String.format("%02x", b));
            }
            return hex.toString();
        } catch (Exception e) {
            throw new IllegalStateException("SHA-256 no disponible", e);
        }
    }
}
