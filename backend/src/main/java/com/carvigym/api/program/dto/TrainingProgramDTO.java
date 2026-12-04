package com.carvigym.api.program.dto;

import com.carvigym.api.program.entity.ProgramGoal;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class TrainingProgramDTO {
    private Long id;
    private Long userId;
    private Long organizationId;
    private String organizationName;
    private Long assignedByUserId;
    private String assignedByName;
    private String name;
    private String description;
    private ProgramGoal goal;
    private Integer durationWeeks;
    private Integer daysPerWeek;
    private Integer currentWeek;
    private Integer deloadWeek;
    private boolean active;
    private LocalDate startedAt;
    private LocalDateTime completedAt;
    private LocalDateTime createdAt;
    private int completedDays;
    private int totalDays;
    private double adherencePct;
    private ProgramDayDTO nextDay;
    private List<ProgramWeekDTO> weeks;
    private List<ProgramDayDTO> days;
    private Integer xpAwarded;
}
