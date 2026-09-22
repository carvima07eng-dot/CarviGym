package com.carvigym.api.friends.dto;

import lombok.*; import java.time.LocalDateTime;
@Data @AllArgsConstructor @NoArgsConstructor @Builder
public class FriendRequestDTO {
    private Long id;
    private Long senderId;
    private String senderUsername;
    private String senderDisplayName;
    private String senderProfileImageUrl;
    private String status;
    private LocalDateTime createdAt;
}
