package com.carvigym.api.friends.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import jakarta.validation.constraints.Size;
import lombok.*;
import org.hibernate.annotations.CreationTimestamp;

import java.time.LocalDateTime;

@Entity
@Table(name = "reminders")
@Getter @Setter @NoArgsConstructor @AllArgsConstructor @Builder
public class Reminder {

    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "sender_id", nullable = false)
    private User sender;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "receiver_id", nullable = false)
    private User receiver;

    @Size(max = 200)
    @Column(nullable = false, length = 200)
    private String message;

    @Builder.Default @Column(nullable = false)
    private Boolean isRead = false;

    @CreationTimestamp @Column(updatable = false)
    private LocalDateTime createdAt;
}
