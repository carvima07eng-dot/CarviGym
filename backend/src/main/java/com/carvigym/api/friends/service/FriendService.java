package com.carvigym.api.friends.service;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.friends.dto.FriendDTO;
import com.carvigym.api.friends.dto.FriendRequestDTO;
import com.carvigym.api.friends.entity.FriendRequest;
import com.carvigym.api.friends.entity.FriendRequestStatus;
import com.carvigym.api.friends.entity.Friendship;
import com.carvigym.api.friends.repository.FriendRequestRepository;
import com.carvigym.api.friends.repository.FriendshipRepository;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.util.List;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class FriendService {

    private final FriendshipRepository friendshipRepository;
    private final FriendRequestRepository friendRequestRepository;
    private final UserRepository userRepository;

    public List<FriendDTO> getFriends(Long userId) {
        List<Long> friendIds = friendshipRepository.findFriendIds(userId);
        return friendIds.stream()
                .map(id -> userRepository.findById(id).orElse(null))
                .filter(u -> u != null)
                .map(this::toFriendDTO)
                .collect(Collectors.toList());
    }

    @Transactional
    public void sendFriendRequest(Long senderId, Long receiverId) {
        if (senderId.equals(receiverId))
            throw new BadRequestException("No puedes enviarte una solicitud a ti mismo");
        if (!userRepository.existsById(receiverId))
            throw new ResourceNotFoundException("Usuario no encontrado");
        if (friendshipRepository.areFriends(senderId, receiverId))
            throw new BadRequestException("Ya sois amigos");
        if (friendRequestRepository.existsBySenderIdAndReceiverIdAndStatus(senderId, receiverId, FriendRequestStatus.PENDING))
            throw new BadRequestException("Ya existe una solicitud pendiente");

        User sender = userRepository.findById(senderId).orElseThrow();
        User receiver = userRepository.findById(receiverId).orElseThrow();

        FriendRequest request = FriendRequest.builder()
                .sender(sender).receiver(receiver).status(FriendRequestStatus.PENDING).build();
        friendRequestRepository.save(request);
    }

    public List<FriendRequestDTO> getPendingRequests(Long userId) {
        return friendRequestRepository.findByReceiverIdAndStatus(userId, FriendRequestStatus.PENDING)
                .stream().map(this::toRequestDTO).collect(Collectors.toList());
    }

    @Transactional
    public void acceptRequest(Long requestId, Long userId) {
        FriendRequest request = friendRequestRepository.findById(requestId)
                .orElseThrow(() -> new ResourceNotFoundException("Solicitud no encontrada"));
        if (!request.getReceiver().getId().equals(userId))
            throw new BadRequestException("No puedes aceptar esta solicitud");

        request.setStatus(FriendRequestStatus.ACCEPTED);
        request.setRespondedAt(LocalDateTime.now());
        friendRequestRepository.save(request);

        Long u1 = Math.min(request.getSender().getId(), request.getReceiver().getId());
        Long u2 = Math.max(request.getSender().getId(), request.getReceiver().getId());

        if (!friendshipRepository.areFriends(u1, u2)) {
            Friendship friendship = Friendship.builder()
                    .user1(userRepository.findById(u1).orElseThrow())
                    .user2(userRepository.findById(u2).orElseThrow())
                    .build();
            friendshipRepository.save(friendship);
        }
    }

    @Transactional
    public void rejectRequest(Long requestId, Long userId) {
        FriendRequest request = friendRequestRepository.findById(requestId)
                .orElseThrow(() -> new ResourceNotFoundException("Solicitud no encontrada"));
        if (!request.getReceiver().getId().equals(userId))
            throw new BadRequestException("No puedes rechazar esta solicitud");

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

    public List<Long> getFriendIds(Long userId) {
        return friendshipRepository.findFriendIds(userId);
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
