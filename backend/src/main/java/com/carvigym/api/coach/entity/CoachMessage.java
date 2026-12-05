package com.carvigym.api.coach.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDateTime;

@Entity
@Table(name = "coach_messages", indexes = {
        @Index(columnList = "user_id, createdAt"),
        @Index(columnList = "conversation_id, createdAt")
})
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class CoachMessage {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "user_id", nullable = false)
    private User user;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "conversation_id", nullable = false)
    private CoachConversation conversation;

    /** "user" or "assistant", as the chat API names them. */
    @Column(nullable = false, length = 10)
    private String role;

    @Column(nullable = false, length = 8000)
    private String content;

    @Column(name = "actions_json", length = 8000)
    private String actionsJson;

    @Column(nullable = false)
    private LocalDateTime createdAt;
}
