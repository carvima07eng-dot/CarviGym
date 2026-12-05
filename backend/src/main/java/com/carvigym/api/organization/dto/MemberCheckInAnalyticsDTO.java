package com.carvigym.api.organization.dto;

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
public class MemberCheckInAnalyticsDTO {
    private Long organizationId;
    private Long userId;
    private long totalCheckIns90d;
    private double avgWeeklyCheckIns;
    private Integer avgSessionDurationMinutes;
    private String preferredTimeSlot;
    private long classesAttended90d;
    private long classesNoShow90d;
    private Double classAttendanceRatePct;
    private List<WeeklyTrendPoint> weeklyTrend8w;
    private List<CheckInTimelineEntry> recentTimeline;

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class WeeklyTrendPoint {
        private LocalDate weekStart;
        private long checkIns;
    }

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class CheckInTimelineEntry {
        private Long id;
        private String method;
        private LocalDateTime checkedInAt;
        private LocalDateTime checkedOutAt;
        private Integer durationMinutes;
    }
}
