package com.carvigym.api.routine.dto;

import lombok.*;
import java.time.LocalDateTime;
import java.util.List;

@Data
@AllArgsConstructor
@NoArgsConstructor
@Builder
public class RoutineDTO {
    private Long id;
    private Long creatorId;
    private String creatorUsername;
    private String name;
    private String description;
    private Boolean isPublic;
    private Integer timesImported;
    private LocalDateTime createdAt;
    private Long assignedByUserId;
    private String assignedByName;
    private Long assignedByOrgId;
    private String assignedByOrgName;
    private Long sourceRoutineId;
    private String coachNote;
    private Integer targetDaysPerWeek;
    private LocalDateTime assignedAt;
    private Long organizationId;
    private Boolean isClubTemplate;
    private List<RoutineExerciseDTO> exercises;
}
