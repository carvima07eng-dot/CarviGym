package com.carvigym.api.organization.dto;

import com.carvigym.api.organization.entity.BookingStatus;
import com.carvigym.api.organization.entity.MembershipStatus;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class ClassAttendeeDTO {
    private Long userId;
    private String displayName;
    private String username;
    private String profileImageUrl;
    private BookingStatus status;
    private MembershipStatus membershipStatus;
    private LocalDateTime bookedAt;
    private LocalDateTime attendanceMarkedAt;
}
