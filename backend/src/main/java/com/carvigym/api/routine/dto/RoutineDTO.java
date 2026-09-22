package com.carvigym.api.routine.dto;

import lombok.*; import java.time.LocalDateTime; import java.util.List;
@Data @AllArgsConstructor @NoArgsConstructor @Builder
public class RoutineDTO {
    private Long id;
    private Long creatorId;
    private String creatorUsername;
    private String name;
    private String description;
    private Boolean isPublic;
    private Integer timesImported;
    private LocalDateTime createdAt;
    private List<RoutineExerciseDTO> exercises;
}
