package com.carvigym.api.live.dto;

import com.carvigym.api.workout.dto.WorkoutSetDTO;
import lombok.*;

import java.time.LocalDateTime;
import java.util.List;

@Data @AllArgsConstructor @NoArgsConstructor @Builder
public class LiveStatusDTO {
    private Long workoutId;
    private Long userId;
    private String username;
    private LocalDateTime startedAt;
    private Long elapsedSeconds;
    private Integer totalSets;
    private Double totalVolume;
    private List<WorkoutSetDTO> recentSets;
}
