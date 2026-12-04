package com.carvigym.api.organization.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDateTime;

@Entity
@Table(name = "coaching_nudges")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class CoachingNudge {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "organization_id", nullable = false)
    private Organization organization;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "client_user_id", nullable = false)
    private User client;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "sender_user_id", nullable = false)
    private User sender;

    @Builder.Default
    @Column(name = "nudge_type", nullable = false, length = 24)
    private String nudgeType = "CHECKIN";

    @Column(nullable = false, length = 500)
    private String message;

    @Column(name = "chat_message_id")
    private Long chatMessageId;

    @Column(name = "created_at", nullable = false)
    private LocalDateTime createdAt;
}
