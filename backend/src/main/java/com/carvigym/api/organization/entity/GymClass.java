package com.carvigym.api.organization.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDateTime;

@Entity
@Table(name = "gym_classes")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class GymClass {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "organization_id", nullable = false)
    private Organization organization;

    @Column(nullable = false, length = 120)
    private String title;

    @Column(length = 400)
    private String description;

    @Column(nullable = false, length = 30)
    private String category;

    @Column(name = "coach_name", nullable = false, length = 80)
    private String coachName;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "coach_user_id")
    private User coachUser;

    @Column(length = 60)
    private String room;

    @Column(name = "start_time", nullable = false)
    private LocalDateTime startTime;

    @Builder.Default
    @Column(name = "duration_minutes", nullable = false)
    private Integer durationMinutes = 50;

    @Builder.Default
    @Column(nullable = false)
    private Integer capacity = 20;

    @Builder.Default
    @Column(nullable = false)
    private Boolean cancelled = false;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "created_by_user_id", nullable = false)
    private User createdBy;

    @Column(name = "created_at", nullable = false)
    private LocalDateTime createdAt;

    @Column(name = "recurrence_group_id", length = 36)
    private String recurrenceGroupId;
}
