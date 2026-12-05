package com.carvigym.api.organization.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDateTime;

@Entity
@Table(name = "club_announcements")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class ClubAnnouncement {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "organization_id", nullable = false)
    private Organization organization;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "author_id", nullable = false)
    private User author;

    @Column(nullable = false, length = 120)
    private String title;

    @Column(nullable = false, length = 600)
    private String content;

    @Builder.Default
    @Column(nullable = false, length = 24)
    private String category = "GENERAL";

    @Builder.Default
    @Column(nullable = false)
    private Boolean pinned = false;

    @Builder.Default
    @Column(name = "audience_scope", nullable = false, length = 24)
    private String audienceScope = "ALL";

    @Column(name = "target_department", length = 80)
    private String targetDepartment;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "target_coach_user_id")
    private User targetCoach;

    @Builder.Default
    @Column(nullable = false, length = 16)
    private String priority = "NORMAL";

    @Column(name = "expires_at")
    private LocalDateTime expiresAt;

    @Column(name = "created_at", nullable = false)
    private LocalDateTime createdAt;

    @Column(name = "updated_at")
    private LocalDateTime updatedAt;
}
