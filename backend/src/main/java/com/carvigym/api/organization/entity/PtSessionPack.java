package com.carvigym.api.organization.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDate;
import java.time.LocalDateTime;

@Entity
@Table(name = "pt_session_packs")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class PtSessionPack {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "organization_id", nullable = false)
    private Organization organization;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "user_id", nullable = false)
    private User user;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "coach_user_id")
    private User coach;

    @Column(name = "pack_name", nullable = false, length = 120)
    private String packName;

    @Column(name = "total_credits", nullable = false)
    private Integer totalCredits;

    @Column(name = "remaining_credits", nullable = false)
    private Integer remainingCredits;

    @Builder.Default
    @Column(name = "price_eur", nullable = false)
    private Double priceEur = 0.0;

    @Column(name = "expires_at")
    private LocalDate expiresAt;

    @Builder.Default
    @Column(nullable = false, length = 24)
    private String status = "ACTIVE";

    @Column(length = 400)
    private String notes;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "created_by_user_id")
    private User createdBy;

    @Column(name = "created_at", nullable = false)
    private LocalDateTime createdAt;

    @Column(name = "updated_at", nullable = false)
    private LocalDateTime updatedAt;
}
