package com.carvigym.api.gamification.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class BadgeDTO {
    private Long id;
    private String code;
    private String name;
    private String description;
    private String iconUrl;
    private String category;
    private boolean unlocked;
    private LocalDateTime unlockedAt;
}
