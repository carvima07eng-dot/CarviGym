package com.carvigym.api.organization.controller;

import com.carvigym.api.gamification.dto.ChallengeDTO;
import com.carvigym.api.organization.dto.*;
import com.carvigym.api.organization.entity.OrganizationType;
import com.carvigym.api.organization.service.ClubAnnouncementService;
import com.carvigym.api.organization.service.CorporateWellnessAnalyticsService;
import com.carvigym.api.organization.service.OrganizationExportService;
import com.carvigym.api.organization.service.OrganizationService;
import com.carvigym.api.routine.dto.RoutineDTO;
import com.carvigym.api.user.entity.User;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.multipart.MultipartFile;

import java.nio.charset.StandardCharsets;
import java.util.List;

@RestController
@RequestMapping("/api/organizations")
@RequiredArgsConstructor
public class OrganizationController {

    private final OrganizationService organizationService;
    private final OrganizationExportService exportService;
    private final CorporateWellnessAnalyticsService corporateService;
    private final ClubAnnouncementService announcementService;

    // ------------------------------------------------------------------ SaaS Plans & Quotes

    @GetMapping("/plans")
    public ResponseEntity<List<SubscriptionPlanDTO>> getPlans() {
        return ResponseEntity.ok(organizationService.getSubscriptionPlans());
    }

    @PostMapping("/quotes")
    public ResponseEntity<QuoteRequestDTO> createQuote(
            @AuthenticationPrincipal User user,
            @Valid @RequestBody CreateQuoteRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).body(organizationService.createQuoteRequest(user, request));
    }

    @GetMapping("/{orgId}/quotes")
    public ResponseEntity<List<QuoteRequestDTO>> listQuotes(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        return ResponseEntity.ok(organizationService.listQuoteRequests(user, orgId));
    }

    // ------------------------------------------------------------------ Discovery, Creation & Joining

    @GetMapping("/mine")
    public ResponseEntity<List<OrganizationSummaryDTO>> getMine(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(organizationService.listMyOrganizations(user));
    }

    @GetMapping("/directory")
    public ResponseEntity<List<OrganizationSummaryDTO>> getDirectory(@AuthenticationPrincipal User user) {
        return ResponseEntity.ok(organizationService.listPublicDirectory(user));
    }

    @PostMapping
    public ResponseEntity<OrganizationSummaryDTO> create(
            @AuthenticationPrincipal User user,
            @Valid @RequestBody CreateOrganizationRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).body(organizationService.createOrganization(user, request));
    }

    @PostMapping("/demo-sandbox")
    public ResponseEntity<OrganizationSummaryDTO> createDemoSandbox(
            @AuthenticationPrincipal User user,
            @RequestParam(defaultValue = "GYM") OrganizationType type) {
        return ResponseEntity.status(HttpStatus.CREATED).body(organizationService.createDemoSandbox(user, type));
    }

    @PostMapping("/join")
    public ResponseEntity<OrganizationSummaryDTO> join(
            @AuthenticationPrincipal User user,
            @Valid @RequestBody JoinOrganizationRequest request) {
        return ResponseEntity.ok(organizationService.joinByInviteCode(user, request));
    }

    @PostMapping("/{orgId}/join-public")
    public ResponseEntity<OrganizationSummaryDTO> joinPublic(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @RequestBody(required = false) @Valid JoinPublicOrganizationRequest request) {
        return ResponseEntity.ok(organizationService.joinPublicOrganization(user, orgId, request));
    }

    // ------------------------------------------------------------------ Core Club Detail, Dashboard & Wallboard

    @GetMapping("/{orgId}")
    public ResponseEntity<OrganizationDetailDTO> getDetail(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        return ResponseEntity.ok(organizationService.getOrganizationDetail(user, orgId));
    }

    @GetMapping("/{orgId}/b2b-dashboard")
    public ResponseEntity<B2bDashboardDTO> getB2bDashboard(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        return ResponseEntity.ok(organizationService.getB2bDashboard(user, orgId));
    }

    @GetMapping("/{orgId}/wallboard")
    public ResponseEntity<WallboardDTO> getWallboard(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        return ResponseEntity.ok(organizationService.getWallboard(user, orgId));
    }

    // ------------------------------------------------------------------ Kiosk Check-In & Check-Out

    @PostMapping("/{orgId}/check-in")
    public ResponseEntity<CheckInResultDTO> checkIn(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @RequestBody(required = false) @Valid CheckInRequest request) {
        return ResponseEntity.ok(organizationService.checkIn(user, orgId, request));
    }

    @PostMapping("/{orgId}/check-out")
    public ResponseEntity<CheckInResultDTO> checkOut(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @RequestBody(required = false) @Valid CheckInRequest request) {
        return ResponseEntity.ok(organizationService.checkOut(user, orgId, request));
    }

    // ------------------------------------------------------------------ Classes & Announcements

    @PostMapping("/{orgId}/classes")
    public ResponseEntity<GymClassDTO> createClass(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @Valid @RequestBody CreateGymClassRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).body(organizationService.createClass(user, orgId, request));
    }

    @PostMapping("/{orgId}/classes/recurring")
    public ResponseEntity<List<GymClassDTO>> createRecurringClasses(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @Valid @RequestBody CreateRecurringClassesRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(organizationService.createRecurringClasses(user, orgId, request));
    }

    @GetMapping("/{orgId}/classes/{classId}/roster")
    public ResponseEntity<ClassRosterDTO> getClassRoster(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long classId) {
        return ResponseEntity.ok(organizationService.getClassRoster(user, orgId, classId));
    }

    @PutMapping("/{orgId}/classes/{classId}/attendance")
    public ResponseEntity<ClassRosterDTO> markClassAttendance(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long classId,
            @Valid @RequestBody MarkAttendanceRequest request) {
        return ResponseEntity.ok(organizationService.markClassAttendance(user, orgId, classId, request));
    }

    @DeleteMapping("/{orgId}/classes/{classId}")
    public ResponseEntity<Void> cancelClass(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long classId) {
        organizationService.cancelClass(user, orgId, classId);
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/{orgId}/classes/{classId}/book")
    public ResponseEntity<GymClassDTO> bookClass(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long classId) {
        return ResponseEntity.ok(organizationService.bookClass(user, orgId, classId));
    }

    @DeleteMapping("/{orgId}/classes/{classId}/book")
    public ResponseEntity<GymClassDTO> cancelBooking(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long classId) {
        return ResponseEntity.ok(organizationService.cancelBooking(user, orgId, classId));
    }

    @GetMapping("/{orgId}/announcements")
    public ResponseEntity<List<ClubAnnouncementDTO>> listAnnouncements(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        return ResponseEntity.ok(announcementService.listAnnouncements(user, orgId));
    }

    @PostMapping("/{orgId}/announcements")
    public ResponseEntity<ClubAnnouncementDTO> createAnnouncement(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @Valid @RequestBody CreateAnnouncementRequest request,
            HttpServletRequest httpRequest) {
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(announcementService.createAnnouncement(user, orgId, request, httpRequest.getRemoteAddr()));
    }

    @PutMapping("/{orgId}/announcements/{announcementId}")
    public ResponseEntity<ClubAnnouncementDTO> updateAnnouncement(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long announcementId,
            @Valid @RequestBody UpdateAnnouncementRequest request,
            HttpServletRequest httpRequest) {
        return ResponseEntity.ok(announcementService.updateAnnouncement(
                user, orgId, announcementId, request, httpRequest.getRemoteAddr()));
    }

    @DeleteMapping("/{orgId}/announcements/{announcementId}")
    public ResponseEntity<Void> deleteAnnouncement(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long announcementId,
            HttpServletRequest httpRequest) {
        announcementService.deleteAnnouncement(user, orgId, announcementId, httpRequest.getRemoteAddr());
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/{orgId}/announcements/{announcementId}/read")
    public ResponseEntity<ClubAnnouncementDTO> markAnnouncementRead(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long announcementId) {
        return ResponseEntity.ok(announcementService.markRead(user, orgId, announcementId));
    }

    // ------------------------------------------------------------------ Members, RBAC, Removal, Ownership, Self-Service

    @PutMapping("/{orgId}/my-membership")
    public ResponseEntity<OrganizationMemberDTO> updateMyMembership(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @Valid @RequestBody UpdateMyMembershipRequest request) {
        return ResponseEntity.ok(corporateService.updateMyMembership(user, orgId, request));
    }

    @PutMapping("/{orgId}/members/{memberUserId}")
    public ResponseEntity<OrganizationMemberDTO> updateMember(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long memberUserId,
            @Valid @RequestBody UpdateMemberRequest request) {
        return ResponseEntity.ok(organizationService.updateMember(user, orgId, memberUserId, request));
    }

    @DeleteMapping("/{orgId}/members/{memberUserId}")
    public ResponseEntity<Void> removeMember(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long memberUserId) {
        organizationService.removeMember(user, orgId, memberUserId);
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/{orgId}/transfer-ownership")
    public ResponseEntity<OrganizationSummaryDTO> transferOwnership(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @Valid @RequestBody TransferOwnershipRequest request) {
        return ResponseEntity.ok(organizationService.transferOwnership(user, orgId, request));
    }

    @PostMapping("/{orgId}/members/{memberUserId}/outreach")
    public ResponseEntity<Void> sendOutreach(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long memberUserId,
            @Valid @RequestBody OutreachRequest request) {
        organizationService.sendRetentionOutreach(user, orgId, memberUserId, request);
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/{orgId}/members/{memberUserId}/assign-routine")
    public ResponseEntity<RoutineDTO> assignRoutine(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long memberUserId,
            @Valid @RequestBody AssignRoutineRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(organizationService.assignRoutineToMember(user, orgId, memberUserId, request));
    }

    // ------------------------------------------------------------------ Subscription, Trial, Logo & Multi-Site

    @PutMapping("/{orgId}/subscription")
    public ResponseEntity<OrganizationSummaryDTO> updateSubscription(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @Valid @RequestBody UpdateSubscriptionRequest request) {
        return ResponseEntity.ok(organizationService.updateSubscription(user, orgId, request));
    }

    @PostMapping("/{orgId}/subscription/start-trial")
    public ResponseEntity<OrganizationSummaryDTO> startTrial(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @Valid @RequestBody StartTrialRequest request) {
        return ResponseEntity.ok(organizationService.startTrial(user, orgId, request));
    }

    @PostMapping(value = "/{orgId}/logo", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public ResponseEntity<OrganizationSummaryDTO> uploadLogo(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @RequestParam("file") MultipartFile file) {
        return ResponseEntity.ok(organizationService.uploadLogo(user, orgId, file));
    }

    @GetMapping("/{orgId}/sites")
    public ResponseEntity<List<OrganizationSummaryDTO>> listSites(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        return ResponseEntity.ok(organizationService.listSites(user, orgId));
    }

    @PostMapping("/{orgId}/sites")
    public ResponseEntity<OrganizationSummaryDTO> createSite(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @Valid @RequestBody CreateSiteRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).body(organizationService.createSite(user, orgId, request));
    }

    // ------------------------------------------------------------------ Executive Exports (NO produces so 403/404 return JSON!)

    @GetMapping("/{orgId}/export/kpi.csv")
    public ResponseEntity<byte[]> exportKpiCsv(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        OrganizationExportService.ExportPayload payload = exportService.exportKpiCsv(user, orgId);
        return ResponseEntity.ok()
                .header(HttpHeaders.CONTENT_DISPOSITION, "attachment; filename=\"" + payload.filename() + "\"")
                .header(HttpHeaders.CACHE_CONTROL, "no-store")
                .header("X-Content-Type-Options", "nosniff")
                .header("Referrer-Policy", "no-referrer")
                .contentType(new MediaType("text", "csv", StandardCharsets.UTF_8))
                .body(payload.content().getBytes(StandardCharsets.UTF_8));
    }

    @GetMapping("/{orgId}/export/executive-report.html")
    public ResponseEntity<byte[]> exportExecutiveReportHtml(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        OrganizationExportService.ExportPayload payload = exportService.exportExecutiveReportHtml(user, orgId);
        ResponseEntity.BodyBuilder builder = ResponseEntity.ok()
                .header(HttpHeaders.CONTENT_DISPOSITION, "inline; filename=\"" + payload.filename() + "\"")
                .header(HttpHeaders.CACHE_CONTROL, "no-store")
                .header("X-Content-Type-Options", "nosniff")
                .header("Referrer-Policy", "no-referrer")
                .contentType(new MediaType("text", "html", StandardCharsets.UTF_8));
        if (payload.cspHeader() != null) {
            builder.header("Content-Security-Policy", payload.cspHeader());
        }
        return builder.body(payload.content().getBytes(StandardCharsets.UTF_8));
    }

    @GetMapping("/{orgId}/export/qr-poster.html")
    public ResponseEntity<byte[]> exportQrPosterHtml(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        OrganizationExportService.ExportPayload payload = exportService.exportQrPosterHtml(user, orgId);
        ResponseEntity.BodyBuilder builder = ResponseEntity.ok()
                .header(HttpHeaders.CONTENT_DISPOSITION, "inline; filename=\"" + payload.filename() + "\"")
                .header(HttpHeaders.CACHE_CONTROL, "no-store")
                .header("X-Content-Type-Options", "nosniff")
                .header("Referrer-Policy", "no-referrer")
                .contentType(new MediaType("text", "html", StandardCharsets.UTF_8));
        if (payload.cspHeader() != null) {
            builder.header("Content-Security-Policy", payload.cspHeader());
        }
        return builder.body(payload.content().getBytes(StandardCharsets.UTF_8));
    }

    // ------------------------------------------------------------------ Corporate Wellness, Departments, Org Challenges & HR

    @GetMapping("/{orgId}/departments/leaderboard")
    public ResponseEntity<List<B2bDashboardDTO.DepartmentStatDTO>> getDepartmentLeaderboard(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        return ResponseEntity.ok(corporateService.getDepartmentLeaderboard(user, orgId));
    }

    @GetMapping("/{orgId}/challenges")
    public ResponseEntity<List<ChallengeDTO>> listOrgChallenges(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        return ResponseEntity.ok(corporateService.listOrgChallenges(user, orgId));
    }

    @PostMapping("/{orgId}/challenges")
    public ResponseEntity<ChallengeDTO> createOrgChallenge(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @Valid @RequestBody CreateOrgChallengeRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(corporateService.createOrgChallenge(user, orgId, request));
    }

    @GetMapping("/{orgId}/challenges/{challengeId}/department-leaderboard")
    public ResponseEntity<List<DepartmentChallengeStandingDTO>> getChallengeDepartmentLeaderboard(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long challengeId) {
        return ResponseEntity.ok(corporateService.getChallengeDepartmentLeaderboard(user, orgId, challengeId));
    }

    @GetMapping("/{orgId}/hr-dashboard")
    public ResponseEntity<HrDashboardDTO> getHrDashboard(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        return ResponseEntity.ok(corporateService.getHrDashboard(user, orgId));
    }

    @PutMapping("/{orgId}/hr-settings")
    public ResponseEntity<HrDashboardDTO> updateHrSettings(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @Valid @RequestBody UpdateHrSettingsRequest request) {
        return ResponseEntity.ok(corporateService.updateHrSettings(user, orgId, request));
    }

    @GetMapping("/{orgId}/hr-report/export")
    public ResponseEntity<?> exportHrReport(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @RequestParam(defaultValue = "csv") String format) {
        if ("json".equalsIgnoreCase(format)) {
            return ResponseEntity.ok()
                    .header(HttpHeaders.CACHE_CONTROL, "no-store")
                    .header("X-Content-Type-Options", "nosniff")
                    .header("Referrer-Policy", "no-referrer")
                    .contentType(MediaType.APPLICATION_JSON)
                    .body(corporateService.exportHrReportJson(user, orgId));
        }
        if (!"csv".equalsIgnoreCase(format)) {
            throw new com.carvigym.api.common.exception.BadRequestException("Formato no soportado. Usa csv o json.");
        }
        String csv = corporateService.exportHrReportCsv(user, orgId);
        return ResponseEntity.ok()
                .header(HttpHeaders.CONTENT_DISPOSITION, "attachment; filename=\"carvigym-hr-wellbeing-" + orgId + ".csv\"")
                .header(HttpHeaders.CACHE_CONTROL, "no-store")
                .header("X-Content-Type-Options", "nosniff")
                .header("Referrer-Policy", "no-referrer")
                .contentType(new MediaType("text", "csv", StandardCharsets.UTF_8))
                .body(csv.getBytes(StandardCharsets.UTF_8));
    }

    // ------------------------------------------------------------------ Leave / Dismantle

    @DeleteMapping("/{orgId}/leave")
    public ResponseEntity<Void> leave(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        organizationService.leaveOrganization(user, orgId);
        return ResponseEntity.noContent().build();
    }
}
