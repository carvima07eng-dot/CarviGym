package com.carvigym.api.chat.dto;

import lombok.*; import java.time.LocalDateTime;
@Data @AllArgsConstructor @NoArgsConstructor @Builder
public class ConversationDTO {
    private Long userId;
    private String username;
    private String displayName;
    private String profileImageUrl;
    private String lastMessage;
    private LocalDateTime lastMessageAt;
    private int unreadCount;
    private Boolean isOnline;
}
