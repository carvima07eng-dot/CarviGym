package com.carvigym.api.social.dto;

import lombok.*;
import java.time.LocalDateTime;

@Data @AllArgsConstructor @NoArgsConstructor @Builder
public class CommentDTO {
    private Long id;
    private Long authorId;
    private String authorUsername;
    private String authorDisplayName;
    private String authorProfileImageUrl;
    private String content;
    private LocalDateTime createdAt;
}
