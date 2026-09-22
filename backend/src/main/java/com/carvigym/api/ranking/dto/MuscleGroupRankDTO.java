package com.carvigym.api.ranking.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.util.List;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class MuscleGroupRankDTO {
    private Long userId;
    private String username;
    private String displayName;
    private String profileImageUrl;
    private List<UserRankDTO> ranks;
}
