package com.carvigym.api.progress.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class LevelDTO {
    private int level;
    private long totalXp;
    /** XP earned inside the current level. */
    private long levelXp;
    /** XP the current level needs in total to reach the next one. */
    private long levelXpNeeded;
}
