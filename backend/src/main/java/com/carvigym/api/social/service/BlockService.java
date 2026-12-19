package com.carvigym.api.social.service;

import com.carvigym.api.chat.entity.ChatMessage;
import com.carvigym.api.chat.repository.ChatMessageRepository;
import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ConflictException;
import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.friends.repository.FriendRequestRepository;
import com.carvigym.api.friends.repository.FriendshipRepository;
import com.carvigym.api.social.dto.BlockedUserDTO;
import com.carvigym.api.social.dto.ContentReportDTO;
import com.carvigym.api.social.dto.ContentReportRequest;
import com.carvigym.api.social.entity.Comment;
import com.carvigym.api.social.entity.ContentReport;
import com.carvigym.api.social.entity.Post;
import com.carvigym.api.social.entity.PostVisibility;
import com.carvigym.api.social.entity.UserBlock;
import com.carvigym.api.social.repository.*;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Locale;
import java.util.Set;

@Service
@RequiredArgsConstructor
public class BlockService {

    private static final Set<String> VALID_REPORT_TARGET_TYPES = Set.of("POST", "COMMENT", "USER", "CHAT_MESSAGE");
    private static final Set<String> VALID_REPORT_REASONS = Set.of(
            "SPAM", "HARASSMENT", "INAPPROPRIATE", "HATE_SPEECH", "MISINFORMATION", "OTHER");

    private final UserBlockRepository blockRepository;
    private final ContentReportRepository reportRepository;
    private final UserRepository userRepository;
    private final FriendshipRepository friendshipRepository;
    private final FriendRequestRepository friendRequestRepository;
    private final FollowRepository followRepository;
    private final PostRepository postRepository;
    private final CommentRepository commentRepository;
    private final ChatMessageRepository chatMessageRepository;

    @Transactional(readOnly = true)
    public boolean isBlockedEitherWay(Long userA, Long userB) {
        if (userA == null || userB == null || userA.equals(userB)) {
            return false;
        }
        return blockRepository.isBlockedEitherWay(userA, userB);
    }

    @Transactional(readOnly = true)
    public Set<Long> getAllBlockedPeerIds(Long userId) {
        if (userId == null) {
            return Set.of();
        }
        return blockRepository.findAllBlockedPeerIds(userId);
    }

    public void assertNotBlocked(Long userA, Long userB, String message) {
        if (isBlockedEitherWay(userA, userB)) {
            throw new ForbiddenException(message);
        }
    }

    @Transactional
    public BlockedUserDTO blockUser(User blocker, Long targetUserId) {
        if (blocker.getId().equals(targetUserId)) {
            throw new BadRequestException("No puedes bloquearte a ti mismo");
        }
        User target = userRepository.findById(targetUserId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));

        UserBlock block = blockRepository.findByBlockerIdAndBlockedId(blocker.getId(), targetUserId)
                .orElseGet(() -> blockRepository.saveAndFlush(UserBlock.builder()
                        .blocker(blocker)
                        .blocked(target)
                        .createdAt(LocalDateTime.now())
                        .build()));

        // Auto-remove existing friendship, friend requests, and follows in both directions
        friendshipRepository.deleteBetween(blocker.getId(), targetUserId);
        friendRequestRepository.deleteAllBetween(blocker.getId(), targetUserId);
        followRepository.deleteAllBetween(blocker.getId(), targetUserId);

        return toDTO(block);
    }

    @Transactional
    public void unblockUser(Long blockerId, Long targetUserId) {
        blockRepository.findByBlockerIdAndBlockedId(blockerId, targetUserId)
                .ifPresent(blockRepository::delete);
    }

    @Transactional(readOnly = true)
    public List<BlockedUserDTO> getBlockedUsers(Long blockerId) {
        return blockRepository.findByBlockerIdOrderByCreatedAtDesc(blockerId).stream()
                .map(BlockService::toDTO)
                .toList();
    }

    @Transactional
    public ContentReportDTO createReport(User reporter, ContentReportRequest req) {
        String targetType = req.getTargetType().trim().toUpperCase(Locale.ROOT);
        if (!VALID_REPORT_TARGET_TYPES.contains(targetType)) {
            throw new BadRequestException("Tipo de contenido no válido. Usa: POST, COMMENT, USER o CHAT_MESSAGE");
        }
        String reason = req.getReason().trim().toUpperCase(Locale.ROOT);
        if (!VALID_REPORT_REASONS.contains(reason)) {
            throw new BadRequestException("Motivo de reporte no válido. Usa: SPAM, HARASSMENT, INAPPROPRIATE, HATE_SPEECH, MISINFORMATION u OTHER");
        }
        Long targetId = req.getTargetId();
        validateReportTargetExists(reporter.getId(), targetType, targetId);

        if (reportRepository.existsByReporterIdAndTargetTypeAndTargetIdAndStatus(
                reporter.getId(), targetType, targetId, "OPEN")) {
            throw new ConflictException("Ya has enviado un reporte abierto sobre este contenido");
        }

        String details = req.getDetails() != null && !req.getDetails().trim().isEmpty()
                ? req.getDetails().trim()
                : null;
        final ContentReport saved;
        try {
            saved = reportRepository.saveAndFlush(ContentReport.builder()
                    .reporter(reporter)
                    .targetType(targetType)
                    .targetId(targetId)
                    .reason(reason)
                    .details(details)
                    .status("OPEN")
                    .createdAt(LocalDateTime.now())
                    .build());
        } catch (org.springframework.dao.DataIntegrityViolationException ex) {
            // Unique constraint race: transaction may be rollback-only; surface deterministic 409.
            throw new ConflictException("Ya has enviado un reporte abierto sobre este contenido");
        }

        return ContentReportDTO.builder()
                .id(saved.getId())
                .targetType(saved.getTargetType())
                .targetId(saved.getTargetId())
                .reason(saved.getReason())
                .details(saved.getDetails())
                .status(saved.getStatus())
                .createdAt(saved.getCreatedAt())
                .build();
    }

    private void validateReportTargetExists(Long reporterId, String targetType, Long targetId) {
        switch (targetType) {
            case "POST" -> {
                Post post = postRepository.findById(targetId)
                        .orElseThrow(() -> new ResourceNotFoundException("Publicación no encontrada"));
                assertCanReportPost(reporterId, post);
            }
            case "COMMENT" -> {
                Comment comment = commentRepository.findById(targetId)
                        .orElseThrow(() -> new ResourceNotFoundException("Comentario no encontrado"));
                assertCanReportPost(reporterId, comment.getPost());
            }
            case "USER" -> {
                if (reporterId.equals(targetId)) {
                    throw new BadRequestException("No puedes reportarte a ti mismo");
                }
                if (!userRepository.existsById(targetId)) {
                    throw new ResourceNotFoundException("Usuario no encontrado");
                }
            }
            case "CHAT_MESSAGE" -> {
                ChatMessage msg = chatMessageRepository.findById(targetId)
                        .orElseThrow(() -> new ResourceNotFoundException("Mensaje no encontrado"));
                boolean isParticipant = msg.getSender().getId().equals(reporterId)
                        || msg.getReceiver().getId().equals(reporterId);
                if (!isParticipant) {
                    throw new ResourceNotFoundException("Mensaje no encontrado");
                }
            }
            default -> throw new BadRequestException("Tipo de contenido no válido");
        }
    }

    /** Prevents outsiders from probing private FRIENDS_ONLY post IDs while still letting victims report after blocking. */
    private void assertCanReportPost(Long reporterId, Post post) {
        if (post.getVisibility() != PostVisibility.FRIENDS_ONLY) {
            return;
        }
        Long authorId = post.getAuthor().getId();
        boolean allowed = authorId.equals(reporterId)
                || friendshipRepository.areFriends(reporterId, authorId)
                || blockRepository.existsByBlockerIdAndBlockedId(reporterId, authorId);
        if (!allowed) {
            throw new ResourceNotFoundException("Publicación no encontrada");
        }
    }

    private static BlockedUserDTO toDTO(UserBlock b) {
        User u = b.getBlocked();
        return BlockedUserDTO.builder()
                .userId(u.getId())
                .username(u.getUsername())
                .displayName(u.getDisplayName())
                .profileImageUrl(u.getProfileImageUrl())
                .blockedAt(b.getCreatedAt())
                .build();
    }
}
