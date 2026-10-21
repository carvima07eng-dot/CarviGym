package com.carvigym.api.coach.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDateTime;

/** One saved chat with the coach; its title is the question that started it. */
@Entity
@Table(name = "coach_conversations", indexes = @Index(columnList = "user_id, updatedAt"))
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class CoachConversation {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "user_id", nullable = false)
    private User user;

    @Column(nullable = false, length = 80)
    private String title;

    @Column(nullable = false)
    private LocalDateTime createdAt;

    /** Moves forward with every question, so the latest chat is listed first. */
    @Column(nullable = false)
    private LocalDateTime updatedAt;
}
