package com.carvigym.api.social.dto;

import lombok.*;

@Data @AllArgsConstructor @NoArgsConstructor @Builder
public class FollowDTO {
    private Long userId;
    private String username;
    private String displayName;
    private String profileImageUrl;
    private boolean followedByMe;
}
