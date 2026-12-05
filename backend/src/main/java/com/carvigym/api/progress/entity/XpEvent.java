package com.carvigym.api.progress.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDateTime;

@Entity
@Table(name = "xp_events", indexes = @Index(columnList = "user_id, createdAt"))
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class XpEvent {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "user_id", nullable = false)
    private User user;

    @Column(nullable = false)
    private Integer amount;

    @Column(nullable = false, length = 120)
    private String description;

    @Column(name = "event_key", length = 120)
    private String eventKey;

    private Long workoutId;

    /** Set explicitly so backfilled events keep the date of the workout that earned them. */
    @Column(nullable = false)
    private LocalDateTime createdAt;
}
