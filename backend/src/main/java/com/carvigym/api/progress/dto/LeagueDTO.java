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
public class LeagueDTO {
    private String league;
    private LocalDate weekStart;
    private LocalDateTime weekEndsAt;
    private int promoteCount;
    private int demoteCount;
    private List<LeagueStandingDTO> standings;
}
