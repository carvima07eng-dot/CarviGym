package com.carvigym.api.user.service;

import com.carvigym.api.auth.jwt.JwtProvider;
import com.carvigym.api.auth.jwt.TokenRevocationService;
import com.carvigym.api.auth.repository.RefreshTokenRepository;
import com.carvigym.api.common.exception.ConflictException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.common.exception.UnauthorizedException;
import com.carvigym.api.config.WebSocketSessionRegistry;
import com.carvigym.api.upload.service.FileStorageService;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import jakarta.persistence.EntityManager;
import jakarta.persistence.PersistenceContext;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.time.LocalDateTime;
import java.util.*;

/**
 * GDPR Art. 20 (Data Portability) and Art. 17 (Right to Erasure) service for the authenticated user.
 */
@Slf4j
@Service
@RequiredArgsConstructor
public class UserGdprService {

    private final UserRepository userRepository;
    private final PasswordEncoder passwordEncoder;
    private final RefreshTokenRepository refreshTokenRepository;
    private final JwtProvider jwtProvider;
    private final TokenRevocationService tokenRevocationService;
    private final WebSocketSessionRegistry webSocketSessionRegistry;
    private final FileStorageService fileStorageService;

    @PersistenceContext
    private EntityManager em;

    @Transactional(readOnly = true)
    public Map<String, Object> exportMyData(Long userId) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));

        Map<String, Object> archive = new LinkedHashMap<>();
        archive.put("schemaVersion", "4.0.0");
        archive.put("exportedAt", Instant.now().toString());
        archive.put("profile", buildProfileMap(user));
        archive.put("workouts", exportWorkouts(userId));
        archive.put("routines", exportRoutines(userId));
        archive.put("wellnessLogs", queryAsMaps(
                "SELECT log_date, calories_consumed, calories_target, protein_g, protein_target_g, " +
                        "carbs_g, carbs_target_g, fat_g, fat_target_g, water_ml, water_target_ml, " +
                        "sleep_hours, energy_level, stress_level, soreness_level, body_weight_kg, steps, notes, updated_at " +
                        "FROM daily_wellness_logs WHERE user_id = :uid ORDER BY log_date DESC",
                userId,
                "logDate", "caloriesConsumed", "caloriesTarget", "proteinG", "proteinTargetG",
                "carbsG", "carbsTargetG", "fatG", "fatTargetG", "waterMl", "waterTargetMl",
                "sleepHours", "energyLevel", "stressLevel", "sorenessLevel", "bodyWeightKg", "steps", "notes", "updatedAt"));
        archive.put("nutritionEntries", queryAsMaps(
                "SELECT id, log_date, meal_type, name, calories, protein_g, carbs_g, fat_g, created_at " +
                        "FROM nutrition_entries WHERE user_id = :uid ORDER BY log_date DESC, id DESC",
                userId,
                "id", "logDate", "mealType", "name", "calories", "proteinG", "carbsG", "fatG", "createdAt"));
        archive.put("mealPresets", queryAsMaps(
                "SELECT id, name, meal_type, calories, protein_g, carbs_g, fat_g, use_count, created_at " +
                        "FROM meal_presets WHERE user_id = :uid ORDER BY use_count DESC, id DESC",
                userId,
                "id", "name", "mealType", "calories", "proteinG", "carbsG", "fatG", "useCount", "createdAt"));
        archive.put("bodyMeasurements", queryAsMaps(
                "SELECT id, measured_on, weight_kg, body_fat_pct, neck_cm, shoulders_cm, chest_cm, waist_cm, hips_cm, " +
                        "left_bicep_cm, right_bicep_cm, left_thigh_cm, right_thigh_cm, left_calf_cm, right_calf_cm, notes, created_at " +
                        "FROM body_measurements WHERE user_id = :uid ORDER BY measured_on DESC",
                userId,
                "id", "measuredOn", "weightKg", "bodyFatPct", "neckCm", "shouldersCm", "chestCm", "waistCm", "hipsCm",
                "leftBicepCm", "rightBicepCm", "leftThighCm", "rightThighCm", "leftCalfCm", "rightCalfCm", "notes", "createdAt"));
        archive.put("trainingPrograms", exportPrograms(userId));
        archive.put("progress", exportProgress(userId));
        archive.put("gamification", exportGamification(userId));
        archive.put("social", exportSocial(userId));
        archive.put("favoriteExercises", queryAsMaps(
                "SELECT f.exercise_id, e.name, f.created_at " +
                        "FROM user_favorite_exercises f JOIN exercises e ON e.id = f.exercise_id " +
                        "WHERE f.user_id = :uid ORDER BY f.created_at DESC",
                userId,
                "exerciseId", "exerciseName", "createdAt"));
        archive.put("reminders", queryAsMaps(
                "SELECT r.id, CASE WHEN r.sender_id = :uid THEN 'SENT' ELSE 'RECEIVED' END AS direction, " +
                        "CASE WHEN r.sender_id = :uid THEN r.receiver_id ELSE r.sender_id END AS counterpart_user_id, " +
                        "r.message, r.created_at " +
                        "FROM reminders r WHERE r.sender_id = :uid OR r.receiver_id = :uid ORDER BY r.created_at DESC",
                userId,
                "id", "direction", "counterpartUserId", "message", "createdAt"));
        archive.put("friendRequests", queryAsMaps(
                "SELECT fr.id, fr.sender_id, fr.receiver_id, fr.status, fr.created_at " +
                        "FROM friend_requests fr WHERE fr.sender_id = :uid OR fr.receiver_id = :uid ORDER BY fr.created_at DESC",
                userId,
                "id", "senderId", "receiverId", "status", "createdAt"));
        archive.put("blocks", queryAsMaps(
                "SELECT ub.id, ub.blocker_id, ub.blocked_id, ub.created_at " +
                        "FROM user_blocks ub WHERE ub.blocker_id = :uid OR ub.blocked_id = :uid ORDER BY ub.created_at DESC",
                userId,
                "id", "blockerId", "blockedId", "createdAt"));
        archive.put("contentReports", queryAsMaps(
                "SELECT id, target_type, target_id, reason, details, status, created_at " +
                        "FROM content_reports WHERE reporter_id = :uid ORDER BY created_at DESC",
                userId,
                "id", "targetType", "targetId", "reason", "details", "status", "createdAt"));
        archive.put("organizations", queryAsMaps(
                "SELECT om.organization_id, o.name, om.role, om.membership_status, om.plan_name, " +
                        "om.department, om.joined_at, om.renewal_date, om.share_wellness_aggregate, om.share_wellness_with_coach " +
                        "FROM organization_members om JOIN organizations o ON o.id = om.organization_id " +
                        "WHERE om.user_id = :uid ORDER BY om.joined_at DESC",
                userId,
                "organizationId", "organizationName", "role", "membershipStatus", "planName",
                "department", "joinedAt", "renewalDate", "shareWellnessAggregate", "shareWellnessWithCoach"));
        archive.put("checkIns", queryAsMaps(
                "SELECT id, organization_id, method, checked_in_at, checked_out_at " +
                        "FROM gym_check_ins WHERE user_id = :uid ORDER BY checked_in_at DESC",
                userId,
                "id", "organizationId", "method", "checkedInAt", "checkedOutAt"));
        archive.put("classBookings", queryAsMaps(
                "SELECT b.id, b.gym_class_id, c.title, b.status, b.booked_at, b.attendance_marked_at " +
                        "FROM gym_class_bookings b JOIN gym_classes c ON c.id = b.gym_class_id " +
                        "WHERE b.user_id = :uid ORDER BY b.booked_at DESC",
                userId,
                "id", "gymClassId", "classTitle", "status", "bookedAt", "attendanceMarkedAt"));
        archive.put("waiverAcceptances", queryAsMaps(
                "SELECT id, organization_id, waiver_template_id, template_version, signed_full_name, " +
                        "parq_flagged, clearance_status, accepted_at " +
                        "FROM member_waiver_acceptances WHERE user_id = :uid ORDER BY accepted_at DESC",
                userId,
                "id", "organizationId", "waiverTemplateId", "templateVersion", "signedFullName",
                "parqFlagged", "clearanceStatus", "acceptedAt"));
        archive.put("ptSessionPacks", queryAsMaps(
                "SELECT id, organization_id, pack_name, total_credits, remaining_credits, price_eur, " +
                        "expires_at, status, created_at " +
                        "FROM pt_session_packs WHERE user_id = :uid ORDER BY created_at DESC",
                userId,
                "id", "organizationId", "packName", "totalCredits", "remainingCredits", "priceEur",
                "expiresAt", "status", "createdAt"));
        archive.put("chatMessages", exportChatMessages(userId));
        archive.put("coachConversations", exportCoachConversations(userId));
        return archive;
    }

    @Transactional
    public void deleteMyAccount(Long userId, String password, String authHeader) {
        User user = userRepository.findByIdForUpdate(userId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));

        if (password == null
                || password.getBytes(StandardCharsets.UTF_8).length > 72
                || !passwordEncoder.matches(password, user.getPasswordHash())) {
            throw new UnauthorizedException("La contraseña no es correcta");
        }

        // Block deletion if user is the sole active OWNER of any multi-member non-demo organization
        List<?> blockingOrgs = em.createNativeQuery(
                        "SELECT o.id, o.name FROM organizations o " +
                                "WHERE o.owner_id = :uid AND o.is_demo = false " +
                                "AND (SELECT COUNT(*) FROM organization_members m " +
                                "     WHERE m.organization_id = o.id AND m.membership_status <> 'LEFT') > 1 " +
                                "AND NOT EXISTS (SELECT 1 FROM organization_members m2 " +
                                "     WHERE m2.organization_id = o.id AND m2.user_id <> :uid " +
                                "       AND m2.role = 'OWNER' AND m2.membership_status = 'ACTIVE')")
                .setParameter("uid", userId)
                .getResultList();
        if (!blockingOrgs.isEmpty()) {
            throw new ConflictException(
                    "Debes transferir la propiedad de tu organización antes de eliminar tu cuenta");
        }

        // Collect all user-owned uploaded media for post-commit filesystem cleanup
        List<String> filesToDelete = new ArrayList<>();
        if (user.getProfileImageUrl() != null) {
            filesToDelete.add(user.getProfileImageUrl());
        }
        List<?> postImages = em.createNativeQuery(
                        "SELECT image_url FROM posts WHERE author_id = :uid AND image_url IS NOT NULL")
                .setParameter("uid", userId)
                .getResultList();
        for (Object img : postImages) {
            if (img != null) filesToDelete.add(img.toString());
        }

        // Immediately invalidate tokenVersion and refresh tokens in DB
        LocalDateTime now = LocalDateTime.now();
        user.setTokenVersion((user.getTokenVersion() == null ? 0 : user.getTokenVersion()) + 1);
        user.setIsOnline(false);
        userRepository.saveAndFlush(user);
        refreshTokenRepository.revokeAllByUserId(userId, now);

        // Handle organizations owned by this user (either transfer to co-owner or dissolve solo/demo org)
        handleOwnedOrganizations(userId, filesToDelete);

        // 1. V11 B2B & Safety child rows
        exec("DELETE FROM retention_interventions WHERE user_id = :uid", userId);
        exec("UPDATE retention_interventions SET assigned_staff_user_id = NULL WHERE assigned_staff_user_id = :uid", userId);
        exec("UPDATE retention_interventions SET chat_message_id = NULL WHERE chat_message_id IN " +
                "(SELECT id FROM chat_messages WHERE sender_id = :uid OR receiver_id = :uid)", userId);
        exec("UPDATE retention_playbooks SET created_by_user_id = NULL WHERE created_by_user_id = :uid", userId);

        exec("DELETE FROM pt_credit_transactions WHERE user_id = :uid", userId);
        exec("UPDATE pt_credit_transactions SET actor_user_id = NULL WHERE actor_user_id = :uid", userId);
        exec("UPDATE pt_credit_transactions SET pack_id = NULL WHERE pack_id IN " +
                "(SELECT id FROM pt_session_packs WHERE user_id = :uid)", userId);
        exec("DELETE FROM pt_session_packs WHERE user_id = :uid", userId);
        exec("UPDATE pt_session_packs SET coach_user_id = NULL WHERE coach_user_id = :uid", userId);
        exec("UPDATE pt_session_packs SET created_by_user_id = NULL WHERE created_by_user_id = :uid", userId);

        exec("DELETE FROM member_waiver_acceptances WHERE user_id = :uid", userId);
        exec("UPDATE club_waiver_templates SET created_by_user_id = NULL WHERE created_by_user_id = :uid", userId);
        exec("UPDATE organization_audit_logs SET actor_user_id = NULL WHERE actor_user_id = :uid", userId);

        exec("DELETE FROM club_announcement_reads WHERE user_id = :uid", userId);
        exec("DELETE FROM club_announcement_reads WHERE announcement_id IN " +
                "(SELECT id FROM club_announcements WHERE author_id = :uid)", userId);
        exec("UPDATE club_announcements SET target_coach_user_id = NULL WHERE target_coach_user_id = :uid", userId);
        exec("DELETE FROM club_announcements WHERE author_id = :uid", userId);

        exec("DELETE FROM meal_presets WHERE user_id = :uid", userId);
        exec("DELETE FROM user_favorite_exercises WHERE user_id = :uid", userId);
        // Remove reports created by the user and reports targeting the user or their content.
        exec("DELETE FROM content_reports WHERE reporter_id = :uid", userId);
        exec("DELETE FROM content_reports WHERE target_type = 'USER' AND target_id = :uid", userId);
        exec("DELETE FROM content_reports WHERE target_type = 'POST' AND target_id IN (SELECT id FROM posts WHERE author_id = :uid)", userId);
        exec("DELETE FROM content_reports WHERE target_type = 'COMMENT' AND target_id IN (SELECT id FROM comments WHERE author_id = :uid)", userId);
        exec("DELETE FROM content_reports WHERE target_type = 'CHAT_MESSAGE' AND target_id IN (SELECT id FROM chat_messages WHERE sender_id = :uid OR receiver_id = :uid)", userId);
        exec("DELETE FROM user_blocks WHERE blocker_id = :uid OR blocked_id = :uid", userId);

        // 2. V10 Programs, Measurements & Attendance
        exec("DELETE FROM body_measurements WHERE user_id = :uid", userId);
        exec("DELETE FROM program_days WHERE program_id IN (SELECT id FROM training_programs WHERE user_id = :uid)", userId);
        exec("UPDATE program_days SET completed_workout_id = NULL WHERE completed_workout_id IN " +
                "(SELECT id FROM workouts WHERE user_id = :uid)", userId);
        exec("UPDATE program_days SET routine_id = NULL WHERE routine_id IN " +
                "(SELECT id FROM routines WHERE creator_id = :uid)", userId);
        exec("DELETE FROM training_programs WHERE user_id = :uid", userId);
        exec("UPDATE training_programs SET assigned_by_user_id = NULL WHERE assigned_by_user_id = :uid", userId);

        exec("DELETE FROM gym_class_bookings WHERE user_id = :uid", userId);
        exec("UPDATE gym_class_bookings SET attendance_marked_by_user_id = NULL WHERE attendance_marked_by_user_id = :uid", userId);

        // 3. V9 & V8 B2B CRM, Classes, Check-ins, Wellness
        exec("DELETE FROM organization_quote_requests WHERE requested_by_user_id = :uid", userId);
        exec("DELETE FROM coaching_nudges WHERE client_user_id = :uid OR sender_user_id = :uid", userId);
        exec("UPDATE coaching_nudges SET chat_message_id = NULL WHERE chat_message_id IN " +
                "(SELECT id FROM chat_messages WHERE sender_id = :uid OR receiver_id = :uid)", userId);
        exec("DELETE FROM coaching_notes WHERE client_user_id = :uid OR author_user_id = :uid", userId);
        exec("UPDATE coaching_notes SET related_workout_id = NULL WHERE related_workout_id IN " +
                "(SELECT id FROM workouts WHERE user_id = :uid)", userId);

        exec("UPDATE gym_classes SET coach_user_id = NULL WHERE coach_user_id = :uid", userId);
        exec("UPDATE gym_classes SET created_by_user_id = " +
                "(SELECT o.owner_id FROM organizations o WHERE o.id = gym_classes.organization_id) " +
                "WHERE created_by_user_id = :uid", userId);

        exec("DELETE FROM gym_check_ins WHERE user_id = :uid", userId);
        exec("UPDATE gym_check_ins SET checked_in_by_user_id = NULL WHERE checked_in_by_user_id = :uid", userId);
        exec("UPDATE organization_members SET assigned_coach_user_id = NULL WHERE assigned_coach_user_id = :uid", userId);
        exec("DELETE FROM organization_members WHERE user_id = :uid", userId);

        exec("DELETE FROM nutrition_entries WHERE user_id = :uid", userId);
        exec("DELETE FROM daily_wellness_logs WHERE user_id = :uid", userId);

        // 4. V5 Boss, V3 Coach, V2 Refresh Tokens
        exec("DELETE FROM boss_damage_logs WHERE user_id = :uid", userId);
        exec("DELETE FROM coach_messages WHERE user_id = :uid", userId);
        exec("DELETE FROM coach_conversations WHERE user_id = :uid", userId);
        exec("DELETE FROM refresh_tokens WHERE user_id = :uid", userId);

        // 5. V1 Progress, Gamification, Social, Chat, Workouts, Routines, Exercises
        exec("DELETE FROM xp_events WHERE user_id = :uid", userId);
        exec("DELETE FROM user_progress WHERE user_id = :uid", userId);
        exec("DELETE FROM user_muscle_ranks WHERE user_id = :uid", userId);
        exec("DELETE FROM user_badges WHERE user_id = :uid", userId);
        exec("DELETE FROM streaks WHERE user_id = :uid", userId);
        exec("DELETE FROM reminders WHERE sender_id = :uid OR receiver_id = :uid", userId);
        exec("DELETE FROM chat_messages WHERE sender_id = :uid OR receiver_id = :uid", userId);

        // Keep other users' post like/comment counters consistent before removing likes/comments
        exec("UPDATE posts SET likes_count = CASE WHEN likes_count > 0 THEN likes_count - 1 ELSE 0 END " +
                "WHERE author_id <> :uid AND id IN (SELECT post_id FROM post_likes WHERE user_id = :uid)", userId);
        exec("DELETE FROM post_likes WHERE user_id = :uid OR post_id IN (SELECT id FROM posts WHERE author_id = :uid)", userId);

        exec("UPDATE posts SET comments_count = CASE " +
                "WHEN comments_count > (SELECT COUNT(*) FROM comments c WHERE c.post_id = posts.id AND c.author_id = :uid) " +
                "THEN comments_count - (SELECT COUNT(*) FROM comments c WHERE c.post_id = posts.id AND c.author_id = :uid) " +
                "ELSE 0 END " +
                "WHERE author_id <> :uid AND id IN (SELECT post_id FROM comments WHERE author_id = :uid)", userId);
        exec("DELETE FROM comments WHERE author_id = :uid OR post_id IN (SELECT id FROM posts WHERE author_id = :uid)", userId);
        exec("DELETE FROM posts WHERE author_id = :uid", userId);

        exec("DELETE FROM follows WHERE follower_id = :uid OR followed_id = :uid", userId);
        exec("DELETE FROM friend_requests WHERE sender_id = :uid OR receiver_id = :uid", userId);
        exec("DELETE FROM friendships WHERE user1_id = :uid OR user2_id = :uid", userId);

        exec("DELETE FROM challenge_participants WHERE user_id = :uid", userId);
        exec("UPDATE challenges SET created_by_id = NULL WHERE created_by_id = :uid", userId);

        exec("DELETE FROM workout_sets WHERE workout_id IN (SELECT id FROM workouts WHERE user_id = :uid)", userId);
        exec("DELETE FROM workouts WHERE user_id = :uid", userId);

        exec("UPDATE workouts SET routine_id = NULL WHERE routine_id IN (SELECT id FROM routines WHERE creator_id = :uid)", userId);
        exec("UPDATE routines SET source_routine_id = NULL WHERE source_routine_id IN " +
                "(SELECT id FROM (SELECT id FROM routines WHERE creator_id = :uid) tmp)", userId);
        exec("UPDATE routines SET assigned_by_user_id = NULL WHERE assigned_by_user_id = :uid", userId);
        exec("DELETE FROM routine_exercises WHERE routine_id IN (SELECT id FROM routines WHERE creator_id = :uid)", userId);
        exec("DELETE FROM routines WHERE creator_id = :uid", userId);

        exec("UPDATE exercises SET created_by_id = NULL WHERE created_by_id = :uid", userId);

        // 6. Delete user row itself
        exec("DELETE FROM users WHERE id = :uid", userId);
        em.flush();
        em.clear();

        Runnable postCommitCleanup = () -> {
            revokeAccessHeader(authHeader);
            webSocketSessionRegistry.closeUserSessions(userId);
            for (String fileUrl : filesToDelete) {
                fileStorageService.deleteFile(fileUrl);
            }
        };

        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                @Override
                public void afterCommit() {
                    postCommitCleanup.run();
                }
            });
        } else {
            postCommitCleanup.run();
        }
    }

    private void handleOwnedOrganizations(Long userId, List<String> filesToDelete) {
        @SuppressWarnings("unchecked")
        List<Object[]> ownedOrgs = em.createNativeQuery(
                        "SELECT id, logo_url FROM organizations WHERE owner_id = :uid")
                .setParameter("uid", userId)
                .getResultList();

        for (Object[] row : ownedOrgs) {
            Long orgId = ((Number) row[0]).longValue();
            String logoUrl = row[1] == null ? null : row[1].toString();

            // Check if another active OWNER exists to inherit ownership
            List<?> coOwners = em.createNativeQuery(
                            "SELECT user_id FROM organization_members " +
                                    "WHERE organization_id = :orgId AND user_id <> :uid " +
                                    "AND role = 'OWNER' AND membership_status = 'ACTIVE' " +
                                    "ORDER BY joined_at ASC")
                    .setParameter("orgId", orgId)
                    .setParameter("uid", userId)
                    .setMaxResults(1)
                    .getResultList();

            if (!coOwners.isEmpty()) {
                Long newOwnerId = ((Number) coOwners.get(0)).longValue();
                em.createNativeQuery("UPDATE organizations SET owner_id = :newOwner WHERE id = :orgId")
                        .setParameter("newOwner", newOwnerId)
                        .setParameter("orgId", orgId)
                        .executeUpdate();
                continue;
            }

            // Solo or demo organization: dissolve cleanly in child-first order
            if (logoUrl != null) {
                filesToDelete.add(logoUrl);
            }
            execOrg("DELETE FROM retention_interventions WHERE organization_id = :oid", orgId);
            execOrg("DELETE FROM retention_playbooks WHERE organization_id = :oid", orgId);
            execOrg("DELETE FROM pt_credit_transactions WHERE organization_id = :oid", orgId);
            execOrg("DELETE FROM pt_session_packs WHERE organization_id = :oid", orgId);
            execOrg("DELETE FROM member_waiver_acceptances WHERE organization_id = :oid", orgId);
            execOrg("DELETE FROM club_waiver_templates WHERE organization_id = :oid", orgId);
            execOrg("DELETE FROM organization_audit_logs WHERE organization_id = :oid", orgId);
            execOrg("DELETE FROM club_announcement_reads WHERE announcement_id IN " +
                    "(SELECT id FROM club_announcements WHERE organization_id = :oid)", orgId);
            execOrg("DELETE FROM club_announcements WHERE organization_id = :oid", orgId);
            execOrg("DELETE FROM gym_class_bookings WHERE gym_class_id IN " +
                    "(SELECT id FROM gym_classes WHERE organization_id = :oid)", orgId);
            execOrg("DELETE FROM gym_classes WHERE organization_id = :oid", orgId);
            execOrg("DELETE FROM gym_check_ins WHERE organization_id = :oid", orgId);
            execOrg("DELETE FROM coaching_nudges WHERE organization_id = :oid", orgId);
            execOrg("DELETE FROM coaching_notes WHERE organization_id = :oid", orgId);
            execOrg("DELETE FROM organization_quote_requests WHERE organization_id = :oid", orgId);
            execOrg("UPDATE training_programs SET organization_id = NULL WHERE organization_id = :oid", orgId);
            execOrg("UPDATE challenges SET organization_id = NULL WHERE organization_id = :oid", orgId);
            execOrg("UPDATE routines SET organization_id = NULL WHERE organization_id = :oid", orgId);
            execOrg("UPDATE routines SET assigned_by_org_id = NULL WHERE assigned_by_org_id = :oid", orgId);
            execOrg("UPDATE organizations SET parent_organization_id = NULL WHERE parent_organization_id = :oid", orgId);
            execOrg("DELETE FROM organization_members WHERE organization_id = :oid", orgId);
            execOrg("DELETE FROM organizations WHERE id = :oid", orgId);
        }
    }

    private void revokeAccessHeader(String authHeader) {
        if (authHeader == null || !authHeader.startsWith("Bearer ")) return;
        jwtProvider.parseClaims(authHeader.substring(7).trim()).ifPresent(claims -> {
            if ("access".equals(claims.get("type", String.class))) {
                String jti = claims.getId();
                Date exp = claims.getExpiration();
                if (jti != null && !jti.isBlank()) {
                    tokenRevocationService.revoke(jti, exp != null ? exp.toInstant() : Instant.now().plusSeconds(900));
                }
            }
        });
    }

    private void exec(String sql, Long userId) {
        em.createNativeQuery(sql).setParameter("uid", userId).executeUpdate();
    }

    private void execOrg(String sql, Long orgId) {
        em.createNativeQuery(sql).setParameter("oid", orgId).executeUpdate();
    }

    private Map<String, Object> buildProfileMap(User user) {
        Map<String, Object> p = new LinkedHashMap<>();
        p.put("id", user.getId());
        p.put("username", user.getUsername());
        p.put("email", user.getEmail());
        p.put("displayName", user.getDisplayName());
        p.put("bio", user.getBio());
        p.put("profileImageUrl", user.getProfileImageUrl());
        p.put("fitnessGoal", user.getFitnessGoal());
        p.put("experienceLevel", user.getExperienceLevel());
        p.put("weeklyGoal", user.getWeeklyGoal());
        p.put("onboardingCompleted", user.getOnboardingCompleted());
        p.put("profileVisibility", user.getProfileVisibility());
        p.put("allowDmsFrom", user.getAllowDmsFrom());
        p.put("avatarMorphology", user.getAvatarMorphology());
        p.put("customCaloriesTarget", user.getCustomCaloriesTarget());
        p.put("customProteinTargetG", user.getCustomProteinTargetG());
        p.put("customCarbsTargetG", user.getCustomCarbsTargetG());
        p.put("customFatTargetG", user.getCustomFatTargetG());
        p.put("customWaterTargetMl", user.getCustomWaterTargetMl());
        p.put("biologicalSex", user.getBiologicalSex());
        p.put("birthYear", user.getBirthYear());
        p.put("activityLevel", user.getActivityLevel());
        p.put("createdAt", str(user.getCreatedAt()));
        p.put("lastSeen", str(user.getLastSeen()));
        return p;
    }

    private List<Map<String, Object>> exportWorkouts(Long userId) {
        List<Map<String, Object>> workouts = queryAsMaps(
                "SELECT id, started_at, finished_at, duration_minutes, total_volume, is_live, routine_id, notes " +
                        "FROM workouts WHERE user_id = :uid ORDER BY started_at DESC",
                userId,
                "id", "startedAt", "finishedAt", "durationMinutes", "totalVolume", "isLive", "routineId", "notes");
        Map<Long, List<Map<String, Object>>> setsByWorkout = new HashMap<>();
        List<Map<String, Object>> allSets = queryAsMaps(
                "SELECT ws.workout_id, ws.id, ws.exercise_id, e.name, ws.set_number, ws.weight, ws.reps, " +
                        "ws.rpe, ws.estimated1rm, ws.completed_at, ws.set_type, ws.superset_group, ws.notes, " +
                        "ws.form_score, ws.verified, ws.avg_velocity, ws.form_feedback " +
                        "FROM workout_sets ws JOIN workouts w ON w.id = ws.workout_id " +
                        "JOIN exercises e ON e.id = ws.exercise_id " +
                        "WHERE w.user_id = :uid ORDER BY ws.workout_id, ws.set_number ASC, ws.id ASC",
                userId,
                "workoutId", "id", "exerciseId", "exerciseName", "setNumber", "weight", "reps",
                "rpe", "estimated1RM", "completedAt", "setType", "supersetGroup", "notes",
                "formScore", "verified", "avgVelocity", "formFeedback");
        for (Map<String, Object> s : allSets) {
            Long wId = ((Number) s.remove("workoutId")).longValue();
            setsByWorkout.computeIfAbsent(wId, k -> new ArrayList<>()).add(s);
        }
        for (Map<String, Object> w : workouts) {
            Long wId = ((Number) w.get("id")).longValue();
            w.put("sets", setsByWorkout.getOrDefault(wId, List.of()));
        }
        return workouts;
    }

    private List<Map<String, Object>> exportRoutines(Long userId) {
        List<Map<String, Object>> routines = queryAsMaps(
                "SELECT id, name, description, is_public, times_imported, created_at, " +
                        "source_routine_id, coach_note, target_days_per_week, assigned_at, " +
                        "assigned_by_user_id, assigned_by_org_id, organization_id, is_club_template " +
                        "FROM routines WHERE creator_id = :uid ORDER BY created_at DESC",
                userId,
                "id", "name", "description", "isPublic", "timesImported", "createdAt",
                "sourceRoutineId", "coachNote", "targetDaysPerWeek", "assignedAt",
                "assignedByUserId", "assignedByOrgId", "organizationId", "isClubTemplate");
        Map<Long, List<Map<String, Object>>> exByRoutine = new HashMap<>();
        List<Map<String, Object>> allEx = queryAsMaps(
                "SELECT re.routine_id, re.exercise_id, e.name, re.order_index, re.target_sets, " +
                        "re.target_reps, re.target_weight, re.rest_seconds, re.notes, re.superset_group " +
                        "FROM routine_exercises re JOIN routines r ON r.id = re.routine_id " +
                        "JOIN exercises e ON e.id = re.exercise_id " +
                        "WHERE r.creator_id = :uid ORDER BY re.routine_id, re.order_index ASC",
                userId,
                "routineId", "exerciseId", "exerciseName", "orderIndex", "targetSets",
                "targetReps", "targetWeight", "restSeconds", "notes", "supersetGroup");
        for (Map<String, Object> ex : allEx) {
            Long rId = ((Number) ex.remove("routineId")).longValue();
            exByRoutine.computeIfAbsent(rId, k -> new ArrayList<>()).add(ex);
        }
        for (Map<String, Object> r : routines) {
            Long rId = ((Number) r.get("id")).longValue();
            r.put("exercises", exByRoutine.getOrDefault(rId, List.of()));
        }
        return routines;
    }

    private List<Map<String, Object>> exportPrograms(Long userId) {
        List<Map<String, Object>> programs = queryAsMaps(
                "SELECT id, name, description, goal, duration_weeks, days_per_week, current_week, " +
                        "deload_week, active, started_at, completed_at, created_at " +
                        "FROM training_programs WHERE user_id = :uid ORDER BY created_at DESC",
                userId,
                "id", "name", "description", "goal", "durationWeeks", "daysPerWeek", "currentWeek",
                "deloadWeek", "active", "startedAt", "completedAt", "createdAt");
        Map<Long, List<Map<String, Object>>> daysByProg = new HashMap<>();
        List<Map<String, Object>> allDays = queryAsMaps(
                "SELECT pd.program_id, pd.week_number, pd.day_number, pd.title, pd.focus_muscles, " +
                        "pd.is_deload, pd.intensity_rpe_target, pd.volume_multiplier, pd.completed_at " +
                        "FROM program_days pd JOIN training_programs tp ON tp.id = pd.program_id " +
                        "WHERE tp.user_id = :uid ORDER BY pd.program_id, pd.week_number ASC, pd.day_number ASC",
                userId,
                "programId", "weekNumber", "dayNumber", "title", "focusMuscles",
                "isDeload", "intensityRpeTarget", "volumeMultiplier", "completedAt");
        for (Map<String, Object> d : allDays) {
            Long pId = ((Number) d.remove("programId")).longValue();
            daysByProg.computeIfAbsent(pId, k -> new ArrayList<>()).add(d);
        }
        for (Map<String, Object> p : programs) {
            Long pId = ((Number) p.get("id")).longValue();
            p.put("days", daysByProg.getOrDefault(pId, List.of()));
        }
        return programs;
    }

    private Map<String, Object> exportProgress(Long userId) {
        Map<String, Object> out = new LinkedHashMap<>();
        List<Map<String, Object>> summary = queryAsMaps(
                "SELECT total_xp, league, last_result, last_result_position, last_result_week " +
                        "FROM user_progress WHERE user_id = :uid",
                userId,
                "totalXp", "league", "lastResult", "lastResultPosition", "lastResultWeek");
        out.put("summary", summary.isEmpty() ? null : summary.get(0));
        out.put("xpEvents", queryAsMaps(
                "SELECT id, amount, description, workout_id, created_at FROM xp_events WHERE user_id = :uid ORDER BY created_at DESC",
                userId,
                "id", "amount", "description", "workoutId", "createdAt"));
        out.put("muscleRanks", queryAsMaps(
                "SELECT muscle_group, current_rank, rank_points, best1rm, total_volume, updated_at " +
                        "FROM user_muscle_ranks WHERE user_id = :uid ORDER BY muscle_group ASC",
                userId,
                "muscleGroup", "currentRank", "rankPoints", "best1RM", "totalVolume", "updatedAt"));
        return out;
    }

    private Map<String, Object> exportGamification(Long userId) {
        Map<String, Object> out = new LinkedHashMap<>();
        List<Map<String, Object>> streaks = queryAsMaps(
                "SELECT current_streak, longest_streak, last_workout_date, multiplier FROM streaks WHERE user_id = :uid",
                userId,
                "currentStreak", "longestStreak", "lastWorkoutDate", "multiplier");
        out.put("streak", streaks.isEmpty() ? null : streaks.get(0));
        out.put("badges", queryAsMaps(
                "SELECT b.code, b.name, b.category, ub.unlocked_at " +
                        "FROM user_badges ub JOIN badges b ON b.id = ub.badge_id " +
                        "WHERE ub.user_id = :uid ORDER BY ub.unlocked_at DESC",
                userId,
                "code", "name", "category", "unlockedAt"));
        out.put("challenges", queryAsMaps(
                "SELECT cp.challenge_id, c.title, cp.current_value, cp.joined_at, cp.reward_claimed " +
                        "FROM challenge_participants cp JOIN challenges c ON c.id = cp.challenge_id " +
                        "WHERE cp.user_id = :uid ORDER BY cp.joined_at DESC",
                userId,
                "challengeId", "title", "currentValue", "joinedAt", "rewardClaimed"));
        return out;
    }

    private Map<String, Object> exportSocial(Long userId) {
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("posts", queryAsMaps(
                "SELECT id, post_type, visibility, content, image_url, likes_count, comments_count, created_at " +
                        "FROM posts WHERE author_id = :uid ORDER BY created_at DESC",
                userId,
                "id", "postType", "visibility", "content", "imageUrl", "likesCount", "commentsCount", "createdAt"));
        out.put("comments", queryAsMaps(
                "SELECT id, post_id, content, created_at FROM comments WHERE author_id = :uid ORDER BY created_at DESC",
                userId,
                "id", "postId", "content", "createdAt"));
        out.put("followingIds", queryLongList(
                "SELECT followed_id FROM follows WHERE follower_id = :uid ORDER BY followed_id", userId));
        out.put("followerIds", queryLongList(
                "SELECT follower_id FROM follows WHERE followed_id = :uid ORDER BY follower_id", userId));
        out.put("friendIds", queryLongList(
                "SELECT CASE WHEN user1_id = :uid THEN user2_id ELSE user1_id END FROM friendships " +
                        "WHERE user1_id = :uid OR user2_id = :uid", userId));
        out.put("likedPostIds", queryLongList(
                "SELECT post_id FROM post_likes WHERE user_id = :uid ORDER BY post_id DESC", userId));
        return out;
    }

    private List<Map<String, Object>> exportChatMessages(Long userId) {
        @SuppressWarnings("unchecked")
        List<Object[]> rows = em.createNativeQuery(
                        "SELECT id, sender_id, receiver_id, content, is_read, created_at " +
                                "FROM chat_messages WHERE sender_id = :uid OR receiver_id = :uid ORDER BY created_at DESC")
                .setParameter("uid", userId)
                .getResultList();
        List<Map<String, Object>> out = new ArrayList<>(rows.size());
        for (Object[] r : rows) {
            long senderId = ((Number) r[1]).longValue();
            long receiverId = ((Number) r[2]).longValue();
            boolean sent = senderId == userId;
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("id", ((Number) r[0]).longValue());
            m.put("direction", sent ? "SENT" : "RECEIVED");
            m.put("counterpartUserId", sent ? receiverId : senderId);
            m.put("content", r[3]);
            m.put("read", r[4]);
            m.put("createdAt", str(r[5]));
            out.add(m);
        }
        return out;
    }

    private List<Map<String, Object>> exportCoachConversations(Long userId) {
        List<Map<String, Object>> convs = queryAsMaps(
                "SELECT id, title, created_at, updated_at FROM coach_conversations WHERE user_id = :uid ORDER BY updated_at DESC",
                userId,
                "id", "title", "createdAt", "updatedAt");
        Map<Long, List<Map<String, Object>>> msgsByConv = new HashMap<>();
        List<Map<String, Object>> msgs = queryAsMaps(
                "SELECT conversation_id, role, content, created_at FROM coach_messages WHERE user_id = :uid ORDER BY created_at ASC",
                userId,
                "conversationId", "role", "content", "createdAt");
        for (Map<String, Object> m : msgs) {
            Object rawConvId = m.remove("conversationId");
            if (rawConvId instanceof Number n) {
                msgsByConv.computeIfAbsent(n.longValue(), k -> new ArrayList<>()).add(m);
            }
        }
        for (Map<String, Object> c : convs) {
            Long cId = ((Number) c.get("id")).longValue();
            c.put("messages", msgsByConv.getOrDefault(cId, List.of()));
        }
        return convs;
    }

    private List<Map<String, Object>> queryAsMaps(String sql, Long userId, String... keys) {
        @SuppressWarnings("unchecked")
        List<Object[]> rows = em.createNativeQuery(sql)
                .setParameter("uid", userId)
                .getResultList();
        List<Map<String, Object>> result = new ArrayList<>(rows.size());
        for (Object[] row : rows) {
            Map<String, Object> map = new LinkedHashMap<>();
            for (int i = 0; i < keys.length; i++) {
                Object val = row[i];
                if (val instanceof java.sql.Timestamp || val instanceof java.sql.Date || val instanceof LocalDateTime) {
                    map.put(keys[i], val.toString());
                } else {
                    map.put(keys[i], val);
                }
            }
            result.add(map);
        }
        return result;
    }

    private List<Long> queryLongList(String sql, Long userId) {
        List<?> rows = em.createNativeQuery(sql)
                .setParameter("uid", userId)
                .getResultList();
        List<Long> out = new ArrayList<>(rows.size());
        for (Object r : rows) {
            if (r instanceof Number n) {
                out.add(n.longValue());
            }
        }
        return out;
    }

    private static String str(Object value) {
        return value == null ? null : value.toString();
    }
}
