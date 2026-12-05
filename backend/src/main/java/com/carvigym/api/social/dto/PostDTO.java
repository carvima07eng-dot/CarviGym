package com.carvigym.api.social.dto;

import lombok.*;
import java.time.LocalDateTime;
import java.util.Map;

@Data @AllArgsConstructor @NoArgsConstructor @Builder
public class PostDTO {
    private Long id;
    private Long authorId;
    private String authorUsername;
    private String authorDisplayName;
    private String authorProfileImageUrl;
    private String content;
    private String imageUrl;
    private String postType;
    private Long referenceId;
    private String visibility;
    private Integer likesCount;
    private Integer commentsCount;
    private boolean likedByMe;
    private String myReaction;
    private Map<String, Long> reactionCounts;
    private LocalDateTime createdAt;
}
