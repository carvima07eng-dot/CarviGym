package com.carvigym.api.stats.service;

import org.junit.jupiter.api.Test;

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
}
