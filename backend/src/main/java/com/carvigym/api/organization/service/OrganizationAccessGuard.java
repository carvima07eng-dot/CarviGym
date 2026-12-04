package com.carvigym.api.organization.service;

import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.common.exception.PlanUpgradeRequiredException;
import com.carvigym.api.organization.entity.*;
import com.carvigym.api.organization.repository.OrganizationMemberRepository;
import com.carvigym.api.user.entity.User;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/**
 * Centralized multi-tenant RBAC, membership-status enforcement, and SaaS tier feature gating
 * shared across all organization, coaching CRM, HR analytics, and export services.
 */
@Component
@RequiredArgsConstructor
public class OrganizationAccessGuard {

    private final OrganizationMemberRepository memberRepository;

    public OrganizationMember requireMember(Long orgId, Long userId) {
        OrganizationMember member = memberRepository.findByOrganizationIdAndUserId(orgId, userId)
                .orElseThrow(() -> new ForbiddenException("No perteneces a esta organización."));
        if (member.getMembershipStatus() == MembershipStatus.LEFT) {
            throw new ForbiddenException("Ya no perteneces a esta organización.");
        }
        return member;
    }

    public OrganizationMember requireActiveMember(Long orgId, Long userId) {
        OrganizationMember member = requireMember(orgId, userId);
        if (!member.getMembershipStatus().canCheckIn()) {
            throw new ForbiddenException("Tu membresía no está activa en esta organización.");
        }
        return member;
    }

    public OrganizationMember requireStaff(Long orgId, Long userId) {
        OrganizationMember member = requireMember(orgId, userId);
        if (!member.getRole().canManageOperations()) {
            throw new ForbiddenException("Necesitas rol de Coach, Admin o Propietario para esta acción.");
        }
        if (!member.getMembershipStatus().isStaffOperational()) {
            throw new ForbiddenException("Tu membresía de personal no está activa.");
        }
        return member;
    }

    public OrganizationMember requireAdmin(Long orgId, Long userId) {
        OrganizationMember member = requireMember(orgId, userId);
        if (!member.getRole().canManageBillingAndSettings()) {
            throw new ForbiddenException("Solo la dirección del club puede realizar esta acción.");
        }
        if (!member.getMembershipStatus().isStaffOperational()) {
            throw new ForbiddenException("Tu membresía de dirección no está activa.");
        }
        return member;
    }

    public OrganizationMember requireOwner(Long orgId, Long userId) {
        OrganizationMember member = requireMember(orgId, userId);
        if (member.getRole() != OrganizationRole.OWNER) {
            throw new ForbiddenException("Solo el propietario principal del club puede realizar esta acción.");
        }
        if (!member.getMembershipStatus().isStaffOperational()) {
            throw new ForbiddenException("Tu membresía de propietario no está activa.");
        }
        return member;
    }

    public void requireFeature(Organization org, OrganizationFeature feature) {
        SubscriptionTier effective = org.effectiveSubscriptionTier();
        if (!effective.includes(feature)) {
            throw new PlanUpgradeRequiredException(feature);
        }
    }

    public static String displayName(User u) {
        if (u == null) return "";
        return (u.getDisplayName() != null && !u.getDisplayName().isBlank()) ? u.getDisplayName() : u.getUsername();
    }

    public static String trimOrNull(String s) {
        if (s == null) return null;
        String t = s.trim();
        return t.isEmpty() ? null : t;
    }

    public static String clamp(String s, int max) {
        if (s == null) return null;
        return s.length() <= max ? s : s.substring(0, max);
    }

    public static double round1(double v) {
        return Math.round(v * 10.0) / 10.0;
    }

    /** Neutralizes Excel/LibreOffice CSV formula injection per OWASP guidelines. */
    public static String csvCell(Object raw) {
        if (raw == null) return "\"\"";
        String s = String.valueOf(raw).replace("\r\n", " ").replace('\n', ' ').replace('\r', ' ');
        if (!s.isEmpty()) {
            char first = s.charAt(0);
            if (first == '=' || first == '+' || first == '-' || first == '@' || first == '\t') {
                s = "'" + s;
            }
        }
        return "\"" + s.replace("\"", "\"\"") + "\"";
    }
}
