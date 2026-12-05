package com.carvigym.api.friends.service;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.friends.dto.ReminderCreateRequest;
import com.carvigym.api.friends.dto.ReminderDTO;
import com.carvigym.api.friends.entity.Reminder;
import com.carvigym.api.friends.repository.FriendshipRepository;
import com.carvigym.api.friends.repository.ReminderRepository;
import com.carvigym.api.social.service.BlockService;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.Set;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class ReminderService {

    private final ReminderRepository reminderRepository;
    private final FriendshipRepository friendshipRepository;
    private final UserRepository userRepository;
    private final BlockService blockService;

    @Transactional
    public ReminderDTO sendReminder(ReminderCreateRequest request, User sender) {
        blockService.assertNotBlocked(sender.getId(), request.getReceiverId(),
                "No puedes enviar recordatorios a este usuario");
        if (!friendshipRepository.areFriends(sender.getId(), request.getReceiverId()))
            throw new BadRequestException("Solo puedes enviar recordatorios a amigos");

        User receiver = userRepository.findById(request.getReceiverId())
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));

        Reminder reminder = Reminder.builder()
                .sender(sender).receiver(receiver).message(request.getMessage()).build();
        reminder = reminderRepository.save(reminder);
        return toDTO(reminder);
    }

    @Transactional(readOnly = true)
    public List<ReminderDTO> getReminders(Long userId) {
        Set<Long> blockedIds = blockService.getAllBlockedPeerIds(userId);
        return reminderRepository.findByReceiverIdOrderByCreatedAtDesc(userId)
                .stream()
                .filter(r -> !blockedIds.contains(r.getSender().getId()))
                .map(this::toDTO)
                .collect(Collectors.toList());
    }

    @Transactional
    public void markAsRead(Long reminderId, Long userId) {
        Reminder reminder = reminderRepository.findById(reminderId)
                .orElseThrow(() -> new ResourceNotFoundException("Recordatorio no encontrado"));
        if (!reminder.getReceiver().getId().equals(userId))
            throw new ForbiddenException("No puedes marcar este recordatorio");
        reminder.setIsRead(true);
        reminderRepository.save(reminder);
    }

    private ReminderDTO toDTO(Reminder r) {
        return ReminderDTO.builder()
                .id(r.getId()).senderId(r.getSender().getId())
                .senderUsername(r.getSender().getUsername())
                .senderDisplayName(r.getSender().getDisplayName())
                .message(r.getMessage()).isRead(r.getIsRead()).createdAt(r.getCreatedAt()).build();
    }
}
