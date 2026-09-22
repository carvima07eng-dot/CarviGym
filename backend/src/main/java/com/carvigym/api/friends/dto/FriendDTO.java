package com.carvigym.api.friends.dto;

import lombok.*;
@Data @AllArgsConstructor @NoArgsConstructor @Builder
public class FriendDTO {
    private Long userId;
    private String username;
    private String displayName;
    private String profileImageUrl;
    private Boolean isOnline;
}
