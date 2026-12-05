package com.carvigym.api.social.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class BlockedUserDTO {
    private Long userId;
    private String username;
    private String displayName;
    private String profileImageUrl;
    private LocalDateTime blockedAt;
}
