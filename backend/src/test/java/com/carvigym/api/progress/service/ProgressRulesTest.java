package com.carvigym.api.progress.service;

import com.carvigym.api.progress.dto.LevelDTO;
import com.carvigym.api.progress.entity.League;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;

import static org.assertj.core.api.Assertions.assertThat;

class ProgressRulesTest {

    @Test
    void levelsGetProgressivelyMoreExpensive() {
        assertThat(ProgressService.xpForLevel(1)).isZero();
        assertThat(ProgressService.xpForLevel(2)).isEqualTo(200);
        assertThat(ProgressService.xpForLevel(3)).isEqualTo(500);
        assertThat(ProgressService.xpForLevel(4)).isEqualTo(900);
    }

    @Test
    void levelOfSplitsXpIntoTheCurrentLevel() {
        assertThat(ProgressService.levelOf(0).getLevel()).isEqualTo(1);
        assertThat(ProgressService.levelOf(199).getLevel()).isEqualTo(1);

        LevelDTO level = ProgressService.levelOf(650);
        assertThat(level.getLevel()).isEqualTo(3);
        assertThat(level.getLevelXp()).isEqualTo(150);
        assertThat(level.getLevelXpNeeded()).isEqualTo(400);
    }

    @Test
    void zonesPromoteActiveLeadersAndDemoteIdleUsers() {
        int promote = ProgressService.promoteCount(League.GOLD, 10);
        int demote = ProgressService.demoteCount(League.GOLD, 10);
        assertThat(promote).isEqualTo(3);
        assertThat(demote).isEqualTo(2);

        assertThat(ProgressService.zone(League.GOLD, 0, 10, promote, demote, 500)).isEqualTo("PROMOTE");
        assertThat(ProgressService.zone(League.GOLD, 4, 10, promote, demote, 300)).isEqualTo("SAFE");
        assertThat(ProgressService.zone(League.GOLD, 9, 10, promote, demote, 100)).isEqualTo("DEMOTE");
        assertThat(ProgressService.zone(League.GOLD, 5, 10, promote, demote, 0)).as("idle").isEqualTo("DEMOTE");
        assertThat(ProgressService.zone(League.GOLD, 0, 10, promote, demote, 0)).as("idle leader").isEqualTo("DEMOTE");
    }

    @Test
    void edgeLeaguesNeverMoveOutOfRange() {
        assertThat(ProgressService.promoteCount(League.DIAMOND, 10)).isZero();
        assertThat(ProgressService.demoteCount(League.BRONZE, 10)).isZero();
        assertThat(ProgressService.zone(League.BRONZE, 3, 4, 1, 0, 0)).isEqualTo("SAFE");
        assertThat(League.DIAMOND.up()).isEqualTo(League.DIAMOND);
        assertThat(League.BRONZE.down()).isEqualTo(League.BRONZE);
    }

    @Test
    void weeksStartOnMonday() {
        assertThat(ProgressService.weekStartOf(LocalDate.of(2026, 10, 21))).isEqualTo(LocalDate.of(2026, 10, 19));
        assertThat(ProgressService.weekStartOf(LocalDate.of(2026, 10, 19))).isEqualTo(LocalDate.of(2026, 10, 19));
        assertThat(ProgressService.weekStartOf(LocalDate.of(2026, 10, 25))).isEqualTo(LocalDate.of(2026, 10, 19));
    }
}
