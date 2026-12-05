package com.carvigym.api.organization.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDate;
import java.time.LocalDateTime;

@Entity
@Table(
    name = "organization_members",
    uniqueConstraints = @UniqueConstraint(name = "uk_org_member_org_user", columnNames = {"organization_id", "user_id"})
)
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class OrganizationMember {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "organization_id", nullable = false)
    private Organization organization;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "user_id", nullable = false)
    private User user;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private OrganizationRole role;

    @Builder.Default
    @Enumerated(EnumType.STRING)
    @Column(name = "membership_status", nullable = false, length = 20)
    private MembershipStatus membershipStatus = MembershipStatus.ACTIVE;

    @Builder.Default
    @Column(name = "plan_name", nullable = false, length = 60)
    private String planName = "Plan Ilimitado";

    @Builder.Default
    @Column(name = "monthly_price_eur", nullable = false)
    private Double monthlyPriceEur = 49.0;

    @Column(length = 80)
    private String department;

    @Column(name = "pass_token", nullable = false, unique = true, length = 40)
    private String passToken;

    @Column(name = "renewal_date")
    private LocalDate renewalDate;

    @Column(name = "joined_at", nullable = false)
    private LocalDateTime joinedAt;

    @Column(name = "last_outreach_at")
    private LocalDateTime lastOutreachAt;

    @Builder.Default
    @Column(name = "share_wellness_aggregate", nullable = false)
    private Boolean shareWellnessAggregate = false;

    @Column(name = "wellness_consent_updated_at")
    private LocalDateTime wellnessConsentUpdatedAt;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "assigned_coach_user_id")
    private User assignedCoach;

    @Builder.Default
    @Column(name = "coaching_capacity", nullable = false)
    private Integer coachingCapacity = 25;

    @Column(name = "coach_specialty", length = 100)
    private String coachSpecialty;

    @Column(name = "target_workouts_per_week")
    private Integer targetWorkoutsPerWeek;

    @Column(name = "target_weight_kg")
    private Double targetWeightKg;

    @Column(name = "target_calories")
    private Integer targetCalories;

    @Column(name = "target_protein_g")
    private Integer targetProteinG;

    @Column(name = "body_goal_summary", length = 240)
    private String bodyGoalSummary;

    @Column(name = "goal_target_date")
    private LocalDate goalTargetDate;

    @Column(name = "last_coach_checkin_at")
    private LocalDateTime lastCoachCheckinAt;

    @Builder.Default
    @Column(name = "share_wellness_with_coach", nullable = false)
    private Boolean shareWellnessWithCoach = false;

    @Column(name = "emergency_contact_name", length = 100)
    private String emergencyContactName;

    @Column(name = "emergency_contact_phone", length = 32)
    private String emergencyContactPhone;

    @Column(name = "emergency_contact_relation", length = 40)
    private String emergencyContactRelation;

    @Builder.Default
    @Column(name = "parq_clearance_status", nullable = false, length = 24)
    private String parqClearanceStatus = "UNSIGNED";

    @Builder.Default
    @Column(name = "pt_credits_remaining", nullable = false)
    private Integer ptCreditsRemaining = 0;

    @Version
    @Builder.Default
    @Column(nullable = false)
    private Long version = 0L;
}
