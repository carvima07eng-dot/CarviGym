package com.carvigym.api.progress.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.util.List;

/** What a finished workout earned, shown on the summary screen. */
@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class XpAwardDTO {
    private int total;
    private double multiplier;
    private List<XpItemDTO> items;
    private int levelBefore;
    private int levelAfter;
    private LevelDTO level;
    private String league;
}
