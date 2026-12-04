package com.carvigym.api.organization.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.util.List;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class ClassRosterDTO {
    private GymClassDTO classInfo;
    private long confirmedCount;
    private long waitlistCount;
    private long attendedCount;
    private long noShowCount;
    private List<ClassAttendeeDTO> attendees;
}
