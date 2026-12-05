package com.carvigym.api.friends.service;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.common.exception.TooManyRequestsException;
import com.carvigym.api.friends.dto.FriendDTO;
import com.carvigym.api.friends.dto.FriendRequestDTO;
import com.carvigym.api.friends.entity.FriendRequest;
import com.carvigym.api.friends.entity.FriendRequestStatus;
import com.carvigym.api.friends.entity.Friendship;
import com.carvigym.api.friends.repository.FriendRequestRepository;
import com.carvigym.api.friends.repository.FriendshipRepository;
import com.carvigym.api.gamification.service.BadgeService;
import com.carvigym.api.social.service.BlockService;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Duration;
import java.time.LocalDateTime;
import java.util.List;
import java.util.Set;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class FriendService {

    public static final int REJECT_COOLDOWN_DAYS = 7;

    private final FriendshipRepository friendshipRepository;
    private final FriendRequestRepository friendRequestRepository;
    private final UserRepository userRepository;
    private final BlockService blockService;
    private final BadgeService badgeService;

    @Transactional(readOnly = true)
    public List<FriendDTO> getFriends(Long userId) {
        List<Long> friendIds = friendshipRepository.findFriendIds(userId);
        if (friendIds.isEmpty()) return List.of();
        Set<Long> blockedIds = blockService.getAllBlockedPeerIds(userId);
        List<Long> visibleIds = blockedIds.isEmpty()
                ? friendIds
                : friendIds.stream().filter(id -> !blockedIds.contains(id)).toList();
        if (visibleIds.isEmpty()) return List.of();
        return userRepository.findAllById(visibleIds).stream()
                .map(this::toFriendDTO)
                .collect(Collectors.toList());
    }

    @Transactional
    public void sendFriendRequest(Long senderId, Long receiverId) {
        if (senderId.equals(receiverId))
            throw new BadRequestException("No puedes enviarte una solicitud a ti mismo");
        User receiver = userRepository.findById(receiverId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));
        blockService.assertNotBlocked(senderId, receiverId, "No puedes enviar solicitudes de amistad a este usuario");
        if (friendshipRepository.areFriends(senderId, receiverId))
            throw new BadRequestException("Ya sois amigos");
        if (friendRequestRepository.existsBySenderIdAndReceiverIdAndStatus(senderId, receiverId, FriendRequestStatus.PENDING))
            throw new BadRequestException("Ya existe una solicitud pendiente");
        if (friendRequestRepository.existsBySenderIdAndReceiverIdAndStatus(receiverId, senderId, FriendRequestStatus.PENDING))
            throw new BadRequestException("Este usuario ya te ha enviado una solicitud pendiente");

        FriendRequest existing = friendRequestRepository.findBySenderIdAndReceiverId(senderId, receiverId).orElse(null);
        if (existing != null) {
            if (existing.getStatus() == FriendRequestStatus.REJECTED && existing.getRespondedAt() != null) {
                LocalDateTime cooldownEnds = existing.getRespondedAt().plusDays(REJECT_COOLDOWN_DAYS);
                LocalDateTime now = LocalDateTime.now();
                if (now.isBefore(cooldownEnds)) {
                    long retrySeconds = Math.max(60L, Duration.between(now, cooldownEnds).getSeconds());
                    throw new TooManyRequestsException(
                            "Tu solicitud anterior fue rechazada. Debes esperar " + REJECT_COOLDOWN_DAYS
                                    + " días antes de volver a enviarla.",
                            retrySeconds);
                }
            }
            existing.setStatus(FriendRequestStatus.PENDING);
            existing.setRespondedAt(null);
            friendRequestRepository.save(existing);
            return;
        }

        User sender = userRepository.findById(senderId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));
        FriendRequest request = FriendRequest.builder()
                .sender(sender).receiver(receiver).status(FriendRequestStatus.PENDING).build();
        friendRequestRepository.save(request);
    }

    @Transactional(readOnly = true)
    public List<FriendRequestDTO> getPendingRequests(Long userId) {
        Set<Long> blockedIds = blockService.getAllBlockedPeerIds(userId);
        return friendRequestRepository.findByReceiverIdAndStatus(userId, FriendRequestStatus.PENDING)
                .stream()
                .filter(r -> !blockedIds.contains(r.getSender().getId()))
                .map(this::toRequestDTO)
                .collect(Collectors.toList());
    }

    @Transactional
    public void acceptRequest(Long requestId, Long userId) {
        FriendRequest request = friendRequestRepository.findById(requestId)
                .orElseThrow(() -> new ResourceNotFoundException("Solicitud no encontrada"));
        if (!request.getReceiver().getId().equals(userId))
            throw new ForbiddenException("No puedes aceptar esta solicitud");
        if (request.getStatus() != FriendRequestStatus.PENDING)
            throw new BadRequestException("Esta solicitud ya ha sido respondida");

        Long senderId = request.getSender().getId();
        Long receiverId = request.getReceiver().getId();
        blockService.assertNotBlocked(senderId, receiverId, "No puedes aceptar solicitudes de un usuario bloqueado");

        request.setStatus(FriendRequestStatus.ACCEPTED);
        request.setRespondedAt(LocalDateTime.now());
        friendRequestRepository.save(request);

        Long u1 = Math.min(senderId, receiverId);
        Long u2 = Math.max(senderId, receiverId);

        if (!friendshipRepository.areFriends(u1, u2)) {
            User first = u1.equals(senderId) ? request.getSender() : request.getReceiver();
            User second = u2.equals(senderId) ? request.getSender() : request.getReceiver();
            Friendship friendship = Friendship.builder()
                    .user1(first)
                    .user2(second)
                    .build();
            friendshipRepository.saveAndFlush(friendship);
        }

        // Award social badges (+100 XP idempotently) in deterministic userId ASC order
        badgeService.checkAndAwardBadgesWithXp(u1);
        badgeService.checkAndAwardBadgesWithXp(u2);
    }

    @Transactional
    public void rejectRequest(Long requestId, Long userId) {
        FriendRequest request = friendRequestRepository.findById(requestId)
                .orElseThrow(() -> new ResourceNotFoundException("Solicitud no encontrada"));
        if (!request.getReceiver().getId().equals(userId))
            throw new ForbiddenException("No puedes rechazar esta solicitud");
        if (request.getStatus() != FriendRequestStatus.PENDING)
            throw new BadRequestException("Esta solicitud ya ha sido respondida");

        request.setStatus(FriendRequestStatus.REJECTED);
        request.setRespondedAt(LocalDateTime.now());
        friendRequestRepository.save(request);
    }

    @Transactional
    public void removeFriend(Long userId, Long friendId) {
        Friendship friendship = friendshipRepository.findFriendship(userId, friendId)
                .orElseThrow(() -> new BadRequestException("No sois amigos"));
        friendshipRepository.delete(friendship);
    }

    @Transactional(readOnly = true)
    public List<Long> getFriendIds(Long userId) {
        List<Long> friendIds = friendshipRepository.findFriendIds(userId);
        if (friendIds.isEmpty()) return List.of();
        Set<Long> blockedIds = blockService.getAllBlockedPeerIds(userId);
        if (blockedIds.isEmpty()) return friendIds;
        return friendIds.stream().filter(id -> !blockedIds.contains(id)).toList();
    }

    private FriendDTO toFriendDTO(User user) {
        return FriendDTO.builder()
                .userId(user.getId()).username(user.getUsername())
                .displayName(user.getDisplayName()).profileImageUrl(user.getProfileImageUrl())
                .isOnline(user.getIsOnline()).build();
    }

    private FriendRequestDTO toRequestDTO(FriendRequest r) {
        User sender = r.getSender();
        return FriendRequestDTO.builder()
                .id(r.getId()).senderId(sender.getId())
                .senderUsername(sender.getUsername()).senderDisplayName(sender.getDisplayName())
                .senderProfileImageUrl(sender.getProfileImageUrl())
                .status(r.getStatus().name()).createdAt(r.getCreatedAt()).build();
    }
}
