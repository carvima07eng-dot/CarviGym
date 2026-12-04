package com.carvigym.api.config;

import com.carvigym.api.auth.repository.RefreshTokenRepository;
import com.carvigym.api.organization.repository.OrganizationMemberRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.time.LocalDateTime;

/** Periodic database hygiene: purges expired refresh tokens and transitions overdue club memberships. */
@Slf4j
@Component
@RequiredArgsConstructor
public class MaintenanceScheduler {

    private final RefreshTokenRepository refreshTokenRepository;
    private final OrganizationMemberRepository organizationMemberRepository;

    @Scheduled(cron = "0 15 4 * * *")
    @Transactional
    public void cleanupExpiredRefreshTokens() {
        refreshTokenRepository.deleteExpired(LocalDateTime.now());
        log.debug("Limpieza diaria de refresh tokens expirados ejecutada");
    }

    @Scheduled(cron = "0 20 4 * * *")
    @Transactional
    public void expireOverdueOrgMemberships() {
        int expired = organizationMemberRepository.expireOverdueMemberships(LocalDate.now());
        if (expired > 0) {
            log.info("Se marcaron como EXPIRED {} membresías con fecha de renovación vencida", expired);
        }
    }
}
