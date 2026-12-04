package com.carvigym.api.chat.service;

import com.carvigym.api.chat.dto.ChatMessageDTO;
import com.carvigym.api.chat.dto.ConversationDTO;
import com.carvigym.api.chat.entity.ChatMessage;
import com.carvigym.api.chat.repository.ChatMessageRepository;
import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.common.util.PaginationUtils;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class ChatService {

    public static final int MAX_MESSAGE_LENGTH = 1000;

    private final ChatMessageRepository messageRepository;
    private final UserRepository userRepository;
    private final SimpMessagingTemplate messagingTemplate;

    @Transactional
    public ChatMessageDTO sendMessage(Long senderId, Long receiverId, String content) {
        if (content == null || content.isBlank()) {
            throw new BadRequestException("El mensaje no puede estar vacío");
        }
        String trimmed = content.trim();
        if (trimmed.length() > MAX_MESSAGE_LENGTH) {
            throw new BadRequestException("El mensaje no puede superar los " + MAX_MESSAGE_LENGTH + " caracteres");
        }
        if (senderId.equals(receiverId)) {
            throw new BadRequestException("No puedes enviarte mensajes a ti mismo");
        }
        User sender = userRepository.findById(senderId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));
        User receiver = userRepository.findById(receiverId)
                .orElseThrow(() -> new ResourceNotFoundException("Destinatario no encontrado"));

        ChatMessage message = ChatMessage.builder()
                .sender(sender).receiver(receiver).content(trimmed).build();
        ChatMessageDTO dto = toDTO(messageRepository.save(message));

        Runnable dispatch = () -> {
            messagingTemplate.convertAndSendToUser(receiverId.toString(), "/queue/messages", dto);
            messagingTemplate.convertAndSendToUser(senderId.toString(), "/queue/messages", dto);
        };
        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                @Override
                public void afterCommit() {
                    dispatch.run();
                }
            });
        } else {
            dispatch.run();
        }
        return dto;
    }

    @Transactional(readOnly = true)
    public List<ConversationDTO> getConversations(Long userId) {
        List<ChatMessage> latestMessages = messageRepository.findLatestMessagesPerConversation(userId);
        if (latestMessages.isEmpty()) return List.of();

        Map<Long, Integer> unreadBySender = new HashMap<>();
        for (Object[] row : messageRepository.countUnreadBySender(userId)) {
            unreadBySender.put((Long) row[0], ((Number) row[1]).intValue());
        }

        return latestMessages.stream().map(m -> {
            User other = m.getSender().getId().equals(userId) ? m.getReceiver() : m.getSender();
            int unread = unreadBySender.getOrDefault(other.getId(), 0);
            return ConversationDTO.builder()
                    .userId(other.getId()).username(other.getUsername())
                    .displayName(other.getDisplayName()).profileImageUrl(other.getProfileImageUrl())
                    .lastMessage(m.getContent()).lastMessageAt(m.getCreatedAt())
                    .unreadCount(unread).isOnline(other.getIsOnline()).build();
        }).collect(Collectors.toList());
    }

    @Transactional(readOnly = true)
    public PagedResponse<ChatMessageDTO> getMessages(Long userId, Long otherUserId, int page, int size) {
        Page<ChatMessage> messages = messageRepository.findConversation(
                userId, otherUserId, PaginationUtils.of(page, size));
        List<ChatMessageDTO> content = messages.getContent().stream().map(this::toDTO).collect(Collectors.toList());
        return new PagedResponse<>(content, messages.getNumber(), messages.getSize(),
                messages.getTotalElements(), messages.getTotalPages(), messages.isLast());
    }

    @Transactional
    public void markAsRead(Long senderId, Long receiverId) {
        messageRepository.markAsRead(senderId, receiverId);
    }

    private ChatMessageDTO toDTO(ChatMessage m) {
        return ChatMessageDTO.builder()
                .id(m.getId()).senderId(m.getSender().getId())
                .senderUsername(m.getSender().getUsername())
                .receiverId(m.getReceiver().getId()).content(m.getContent())
                .isRead(m.getIsRead()).createdAt(m.getCreatedAt()).build();
    }
}
