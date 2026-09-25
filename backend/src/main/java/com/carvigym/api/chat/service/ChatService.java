package com.carvigym.api.chat.service;

import com.carvigym.api.chat.dto.ChatMessageDTO;
import com.carvigym.api.chat.dto.ConversationDTO;
import com.carvigym.api.chat.entity.ChatMessage;
import com.carvigym.api.chat.repository.ChatMessageRepository;
import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class ChatService {

    private final ChatMessageRepository messageRepository;
    private final UserRepository userRepository;
    private final SimpMessagingTemplate messagingTemplate;

    @Transactional
    public ChatMessageDTO sendMessage(Long senderId, Long receiverId, String content) {
        if (content == null || content.isBlank()) {
            throw new BadRequestException("El mensaje no puede estar vacío");
        }
        if (content.length() > 2000) {
            throw new BadRequestException("El mensaje no puede superar los 2000 caracteres");
        }
        if (senderId.equals(receiverId)) {
            throw new BadRequestException("No puedes enviarte mensajes a ti mismo");
        }
        User sender = userRepository.findById(senderId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));
        User receiver = userRepository.findById(receiverId)
                .orElseThrow(() -> new ResourceNotFoundException("Destinatario no encontrado"));

        ChatMessage message = ChatMessage.builder()
                .sender(sender).receiver(receiver).content(content.trim()).build();
        ChatMessageDTO dto = toDTO(messageRepository.save(message));
        messagingTemplate.convertAndSendToUser(receiverId.toString(), "/queue/messages", dto);
        messagingTemplate.convertAndSendToUser(senderId.toString(), "/queue/messages", dto);
        return dto;
    }

    public List<ConversationDTO> getConversations(Long userId) {
        List<ChatMessage> latestMessages = messageRepository.findLatestMessagesPerConversation(userId);
        return latestMessages.stream().map(m -> {
            User other = m.getSender().getId().equals(userId) ? m.getReceiver() : m.getSender();
            int unread = messageRepository.countUnread(other.getId(), userId);
            return ConversationDTO.builder()
                    .userId(other.getId()).username(other.getUsername())
                    .displayName(other.getDisplayName()).profileImageUrl(other.getProfileImageUrl())
                    .lastMessage(m.getContent()).lastMessageAt(m.getCreatedAt())
                    .unreadCount(unread).isOnline(other.getIsOnline()).build();
        }).collect(Collectors.toList());
    }

    public PagedResponse<ChatMessageDTO> getMessages(Long userId, Long otherUserId, int page, int size) {
        Page<ChatMessage> messages = messageRepository.findConversation(userId, otherUserId, PageRequest.of(page, size));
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
