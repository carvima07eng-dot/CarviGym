package com.carvigym.api.progress.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class ProgressDTO {
    private LevelDTO level;
    private long weekXp;
    private String league;
    private int leaguePosition;
    private int leagueSize;
    private LocalDateTime weekEndsAt;
    /** PROMOTED, DEMOTED or STAYED for the last closed week, null if none yet. */
    private String lastResult;
    private String lastResultFrom;
    private Integer lastResultPosition;
    private LocalDate lastResultWeek;
    private List<XpEventDTO> recentEvents;
}
