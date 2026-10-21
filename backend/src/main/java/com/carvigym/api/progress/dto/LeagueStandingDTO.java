package com.carvigym.api.progress.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class LeagueStandingDTO {
    private int position;
    private Long userId;
    private String username;
    private String displayName;
    private String profileImageUrl;
    private long weekXp;
    private int level;
    /** PROMOTE, DEMOTE or SAFE. */
    private String zone;
    private boolean me;
}
