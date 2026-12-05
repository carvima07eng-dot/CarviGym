package com.carvigym.api.workout.dto;

import com.carvigym.api.boss.dto.BossHitDTO;
import com.carvigym.api.progress.dto.XpAwardDTO;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;
import java.util.List;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class WorkoutDTO {
    private Long id;
    private Long userId;
    private LocalDateTime startedAt;
    private LocalDateTime finishedAt;
    private String notes;
    private Boolean isLive;
    private Integer durationMinutes;
    private Double totalVolume;
    private int workingSetsCount;
    private int warmupSetsCount;
    private Long routineId;
    private String routineName;
    private List<WorkoutSetDTO> sets;
    /** Only filled in the response to finishing the workout. */
    private XpAwardDTO xpAward;
    /** Only filled in the response to finishing the workout. */
    private BossHitDTO bossHit;
}
