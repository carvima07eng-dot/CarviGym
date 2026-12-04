package com.carvigym.api.routine.entity;

import com.carvigym.api.organization.entity.Organization;
import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import lombok.*;
import org.hibernate.annotations.CreationTimestamp;

import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.List;

@Entity
@Table(name = "routines")
@Getter @Setter @NoArgsConstructor @AllArgsConstructor @Builder
public class Routine {

    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "creator_id", nullable = false)
    private User creator;

    @Column(nullable = false)
    private String name;

    @Column(length = 500)
    private String description;

    @Builder.Default @Column(nullable = false)
    private Boolean isPublic = false;

    @Builder.Default @Column(nullable = false)
    private Integer timesImported = 0;

    @CreationTimestamp @Column(updatable = false)
    private LocalDateTime createdAt;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "assigned_by_user_id")
    private User assignedByUser;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "assigned_by_org_id")
    private Organization assignedByOrg;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "source_routine_id")
    private Routine sourceRoutine;

    @Column(name = "coach_note", length = 400)
    private String coachNote;

    @Column(name = "target_days_per_week")
    private Integer targetDaysPerWeek;

    @Column(name = "assigned_at")
    private LocalDateTime assignedAt;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "organization_id")
    private Organization organization;

    @Builder.Default
    @Column(name = "is_club_template", nullable = false)
    private Boolean isClubTemplate = false;

    @Builder.Default
    @OrderBy("orderIndex ASC")
    @OneToMany(mappedBy = "routine", cascade = CascadeType.ALL, orphanRemoval = true)
    private List<RoutineExercise> exercises = new ArrayList<>();
}
