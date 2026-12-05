package com.carvigym.api.progress.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDate;

@Entity
@Table(name = "user_progress")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class UserProgress {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @OneToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "user_id", unique = true, nullable = false)
    private User user;

    @Builder.Default
    @Column(nullable = false)
    private Long totalXp = 0L;

    @Builder.Default
    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private League league = League.BRONZE;

    /** Outcome of the last closed week: PROMOTED, DEMOTED or STAYED. */
    @Column(length = 20)
    private String lastResult;

    @Enumerated(EnumType.STRING)
    @Column(length = 20)
    private League lastResultFrom;

    private Integer lastResultPosition;

    private LocalDate lastResultWeek;

    @Version
    @Builder.Default
    @Column(nullable = false)
    private Long version = 0L;
}
