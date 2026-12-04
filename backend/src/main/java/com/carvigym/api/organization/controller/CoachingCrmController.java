package com.carvigym.api.organization.controller;

import com.carvigym.api.organization.dto.*;
import com.carvigym.api.organization.service.CoachingCrmService;
import com.carvigym.api.program.dto.GenerateProgramRequest;
import com.carvigym.api.program.dto.TrainingProgramDTO;
import com.carvigym.api.routine.dto.RoutineCreateRequest;
import com.carvigym.api.routine.dto.RoutineDTO;
import com.carvigym.api.user.entity.User;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/organizations/{orgId}/coaching")
@RequiredArgsConstructor
public class CoachingCrmController {

    private final CoachingCrmService coachingCrmService;

    @GetMapping("/roster")
    public ResponseEntity<CoachingRosterDTO> getRoster(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @RequestParam(required = false) Long coachUserId,
            @RequestParam(required = false) String filter,
            @RequestParam(required = false) String search) {
        return ResponseEntity.ok(coachingCrmService.getRoster(user, orgId, coachUserId, filter, search));
    }

    @PutMapping("/clients/{clientUserId}/coach")
    public ResponseEntity<OrganizationMemberDTO> assignCoach(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long clientUserId,
            @RequestBody(required = false) AssignCoachRequest request) {
        return ResponseEntity.ok(coachingCrmService.assignCoach(user, orgId, clientUserId, request));
    }

    @GetMapping("/clients/{clientUserId}")
    public ResponseEntity<ClientDossierDTO> getClientDossier(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long clientUserId) {
        return ResponseEntity.ok(coachingCrmService.getClientDossier(user, orgId, clientUserId));
    }

    @PutMapping("/clients/{clientUserId}/goals")
    public ResponseEntity<ClientDossierDTO> updateClientGoals(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long clientUserId,
            @Valid @RequestBody UpdateClientGoalsRequest request) {
        return ResponseEntity.ok(coachingCrmService.updateClientGoals(user, orgId, clientUserId, request));
    }

    @GetMapping("/notes")
    public ResponseEntity<List<CoachingNoteDTO>> listNotes(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @RequestParam(required = false) Long clientUserId) {
        return ResponseEntity.ok(coachingCrmService.listNotes(user, orgId, clientUserId));
    }

    @PostMapping("/notes")
    public ResponseEntity<CoachingNoteDTO> createNote(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @Valid @RequestBody CreateCoachingNoteRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(coachingCrmService.createNote(user, orgId, request));
    }

    @PutMapping("/notes/{noteId}")
    public ResponseEntity<CoachingNoteDTO> updateNote(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long noteId,
            @Valid @RequestBody UpdateCoachingNoteRequest request) {
        return ResponseEntity.ok(coachingCrmService.updateNote(user, orgId, noteId, request));
    }

    @DeleteMapping("/notes/{noteId}")
    public ResponseEntity<Void> deleteNote(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long noteId) {
        coachingCrmService.deleteNote(user, orgId, noteId);
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/clients/{clientUserId}/nudge")
    public ResponseEntity<CoachingNudgeDTO> sendNudge(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long clientUserId,
            @Valid @RequestBody CreateCoachingNudgeRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(coachingCrmService.sendNudge(user, orgId, clientUserId, request));
    }

    @PostMapping("/clients/{clientUserId}/assign-program")
    public ResponseEntity<TrainingProgramDTO> assignProgram(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long clientUserId,
            @Valid @RequestBody GenerateProgramRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(coachingCrmService.assignProgram(user, orgId, clientUserId, request));
    }

    @GetMapping("/templates")
    public ResponseEntity<List<RoutineDTO>> listTemplates(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        return ResponseEntity.ok(coachingCrmService.listClubTemplates(user, orgId));
    }

    @PostMapping("/templates")
    public ResponseEntity<RoutineDTO> createTemplate(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @Valid @RequestBody RoutineCreateRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(coachingCrmService.createClubTemplate(user, orgId, request));
    }

    @GetMapping("/analytics")
    public ResponseEntity<CoachingAnalyticsDTO> getAnalytics(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        return ResponseEntity.ok(coachingCrmService.getAnalytics(user, orgId));
    }

    @PutMapping("/coaches/{coachUserId}/profile")
    public ResponseEntity<CoachingRosterDTO.CoachSummaryDTO> updateCoachProfile(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId,
            @PathVariable Long coachUserId,
            @Valid @RequestBody UpdateCoachProfileRequest request) {
        return ResponseEntity.ok(coachingCrmService.updateCoachProfile(user, orgId, coachUserId, request));
    }

    @GetMapping("/my-plan")
    public ResponseEntity<MyCoachingPlanDTO> getMyPlan(
            @AuthenticationPrincipal User user,
            @PathVariable Long orgId) {
        return ResponseEntity.ok(coachingCrmService.getMyPlan(user, orgId));
    }
}
