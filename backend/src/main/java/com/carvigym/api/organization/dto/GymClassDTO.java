package com.carvigym.api.organization.dto;

import com.carvigym.api.organization.entity.BookingStatus;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class GymClassDTO {
    private Long id;
    private String title;
    private String description;
    private String category;
    private String coachName;
    private Long coachUserId;
    private String room;
    private LocalDateTime startTime;
    private Integer durationMinutes;
    private Integer capacity;
    private long confirmedCount;
    private long waitlistCount;
    private BookingStatus myBookingStatus;
    private boolean full;
    private String recurrenceGroupId;
}
