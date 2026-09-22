package com.carvigym.api.stats.dto;

import com.carvigym.api.ranking.dto.UserRankDTO;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.util.List;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class ComparisonDTO {
    private Long userId;
    private String username;
    private String displayName;
    private long totalWorkouts;
    private List<UserRankDTO> ranks;
    private List<PersonalRecordDTO> topPRs;
}
