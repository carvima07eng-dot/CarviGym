package com.carvigym.api.stats.service;

import com.carvigym.api.stats.dto.BiomechanicsDTO;
import com.carvigym.api.user.entity.User;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;
import java.util.Collections;
import java.util.List;

import static com.carvigym.api.exercise.entity.MuscleGroup.*;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.within;

class RecoveryRulesTest {

    @Test
    void eightFreshSetsLeaveAMuscleFullyFatigued() {
        assertThat(RecoveryService.fatigue(CHEST, Collections.nCopies(8, 0.0))).isEqualTo(100);
        assertThat(RecoveryService.fatigue(CHEST, Collections.nCopies(20, 0.0))).as("capped").isEqualTo(100);
        assertThat(RecoveryService.fatigue(CHEST, List.of())).isZero();
    }

    @Test
    void fatigueDecaysFasterForSmallMuscles() {
        double chest = RecoveryService.fatigue(CHEST, List.of(24.0));
        double biceps = RecoveryService.fatigue(BICEPS, List.of(24.0));
        assertThat(biceps).isCloseTo(12.5 * Math.exp(-1), within(0.01));
        assertThat(biceps).isLessThan(chest);
    }

    @Test
    void hoursUntilFreshFollowsTheDecayCurve() {
        assertThat(RecoveryService.hoursUntilFresh(CHEST, 100)).isEqualTo(76);
        assertThat(RecoveryService.hoursUntilFresh(BICEPS, 100)).isEqualTo(46);
        assertThat(RecoveryService.hoursUntilFresh(CHEST, 10)).isZero();
    }

    @Test
    void statusThresholds() {
        assertThat(RecoveryService.status(100)).isEqualTo("FRESH");
        assertThat(RecoveryService.status(85)).isEqualTo("FRESH");
        assertThat(RecoveryService.status(60)).isEqualTo("RECOVERING");
        assertThat(RecoveryService.status(49)).isEqualTo("FATIGUED");
    }

    @Test
    void biomechanicsFlagsPushPullImbalanceAndDeloadRecommendation() {
        User u = User.builder().username("test").email("t@t.com").passwordHash("x").build();
        LocalDate today = LocalDate.of(2026, 11, 20);
        BiomechanicsDTO bio = RecoveryService.buildBiomechanics(u, today, 48, 24, 6, 30, 6, 90);

        assertThat(bio.getPushPullRatio()).isEqualTo(4.0);
        assertThat(bio.isDeloadRecommended()).isTrue();
        assertThat(bio.getBalanceScore()).isLessThan(70);
        assertThat(bio.getAlerts()).hasSizeGreaterThanOrEqualTo(3);
    }

    @Test
    void biomechanicsReportsActiveShieldAndCooldown() {
        LocalDate today = LocalDate.of(2026, 11, 20);
        User active = User.builder().username("a").email("a@t.com").passwordHash("x")
                .deloadShieldLastUsed(today.minusDays(2))
                .deloadShieldUntil(today.plusDays(4))
                .build();
        BiomechanicsDTO activeBio = RecoveryService.buildBiomechanics(active, today, 90, 10, 10, 20, 14, 30);
        assertThat(activeBio.isDeloadShieldActive()).isTrue();
        assertThat(activeBio.getDeloadCooldownDays()).isZero();

        User cooling = User.builder().username("b").email("b@t.com").passwordHash("x")
                .deloadShieldLastUsed(today.minusDays(10))
                .deloadShieldUntil(today.minusDays(4))
                .build();
        BiomechanicsDTO coolingBio = RecoveryService.buildBiomechanics(cooling, today, 90, 10, 10, 20, 14, 30);
        assertThat(coolingBio.isDeloadShieldActive()).isFalse();
        assertThat(coolingBio.getDeloadCooldownDays()).isEqualTo(11);
    }
}
