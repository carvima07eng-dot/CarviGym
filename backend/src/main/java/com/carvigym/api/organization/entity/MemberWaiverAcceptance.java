package com.carvigym.api.organization.entity;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.*;
import lombok.*;

import java.time.LocalDateTime;

@Entity
@Table(name = "member_waiver_acceptances")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class MemberWaiverAcceptance {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "organization_id", nullable = false)
    private Organization organization;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "waiver_template_id", nullable = false)
    private ClubWaiverTemplate waiverTemplate;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "user_id", nullable = false)
    private User user;

    @Column(name = "template_version", nullable = false)
    private Integer templateVersion;

    @Column(name = "signed_full_name", nullable = false, length = 120)
    private String signedFullName;

    @Column(name = "parq_answers_json", length = 2000)
    private String parqAnswersJson;

    @Builder.Default
    @Column(name = "parq_flagged", nullable = false)
    private Boolean parqFlagged = false;

    @Builder.Default
    @Column(name = "clearance_status", nullable = false, length = 24)
    private String clearanceStatus = "CLEARED";

    @Column(name = "emergency_contact_name", length = 100)
    private String emergencyContactName;

    @Column(name = "emergency_contact_phone", length = 32)
    private String emergencyContactPhone;

    @Column(name = "emergency_contact_relation", length = 40)
    private String emergencyContactRelation;

    @Column(name = "ip_address", length = 64)
    private String ipAddress;

    @Column(name = "accepted_at", nullable = false)
    private LocalDateTime acceptedAt;
}
