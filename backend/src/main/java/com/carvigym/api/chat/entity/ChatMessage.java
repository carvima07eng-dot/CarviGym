package com.carvigym.api.chat.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import jakarta.validation.constraints.Size;
import lombok.*;
import org.hibernate.annotations.CreationTimestamp;

import java.time.LocalDateTime;

@Entity
@Table(name = "chat_messages", indexes = {
        @Index(name = "idx_chat_sender", columnList = "sender_id"),
        @Index(name = "idx_chat_receiver", columnList = "receiver_id"),
        @Index(name = "idx_chat_created_at", columnList = "createdAt")
})
@Getter @Setter @NoArgsConstructor @AllArgsConstructor @Builder
public class ChatMessage {

    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "sender_id", nullable = false)
    private User sender;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "receiver_id", nullable = false)
    private User receiver;

    @Size(max = 1000)
    @Column(nullable = false, length = 1000)
    private String content;

    @Builder.Default @Column(nullable = false)
    private Boolean isRead = false;

    @CreationTimestamp @Column(updatable = false)
    private LocalDateTime createdAt;
}
