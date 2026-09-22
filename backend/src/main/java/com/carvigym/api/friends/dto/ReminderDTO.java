package com.carvigym.api.friends.dto;

import lombok.*; import java.time.LocalDateTime;
@Data @AllArgsConstructor @NoArgsConstructor @Builder
public class ReminderDTO {
    private Long id;
    private Long senderId;
    private String senderUsername;
    private String senderDisplayName;
    private String message;
    private Boolean isRead;
    private LocalDateTime createdAt;
}
