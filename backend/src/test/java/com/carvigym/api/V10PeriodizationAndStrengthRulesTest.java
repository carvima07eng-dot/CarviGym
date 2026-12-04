package com.carvigym.api;

import com.carvigym.api.program.service.ProgramService;
import com.carvigym.api.stats.service.StatsService;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.within;

class V10PeriodizationAndStrengthRulesTest {

    @Test
    void periodizationRpeAndVolumeRampMonotonicallyAndDeloadDropsCleanly() {
        // 4-week mesocycle with deload (3 accumulation weeks + 1 deload week)
        assertThat(ProgramService.computeWeekRpe(1, 3, false)).isEqualTo(7.0);
        assertThat(ProgramService.computeWeekRpe(2, 3, false)).isEqualTo(8.0);
        assertThat(ProgramService.computeWeekRpe(3, 3, false)).isEqualTo(9.0);
        assertThat(ProgramService.computeWeekRpe(4, 3, true)).isEqualTo(6.5);

        assertThat(ProgramService.computeWeekVolumeMultiplier(1, 3, false)).isEqualTo(1.0);
        assertThat(ProgramService.computeWeekVolumeMultiplier(2, 3, false)).isEqualTo(1.1);
        assertThat(ProgramService.computeWeekVolumeMultiplier(3, 3, false)).isEqualTo(1.2);
        assertThat(ProgramService.computeWeekVolumeMultiplier(4, 3, true)).isEqualTo(0.65);

        // 6-week mesocycle with deload (5 accumulation weeks + 1 deload week)
        double prevRpe = 0.0;
        double prevVol = 0.0;
        for (int w = 1; w <= 5; w++) {
            double rpe = ProgramService.computeWeekRpe(w, 5, false);
            double vol = ProgramService.computeWeekVolumeMultiplier(w, 5, false);
            assertThat(rpe).isGreaterThanOrEqualTo(prevRpe);
            assertThat(vol).isGreaterThanOrEqualTo(prevVol);
            prevRpe = rpe;
            prevVol = vol;
        }
        assertThat(prevRpe).isEqualTo(9.0);
        assertThat(prevVol).isEqualTo(1.2);
    }

    @Test
    void ipfDotsScoreMatchesReferenceAndHandlesBoundaryValuesSafely() {
        assertThat(StatsService.computeDotsScore(0.0, 80.0)).isEqualTo(0.0);
        assertThat(StatsService.computeDotsScore(-50.0, 80.0)).isEqualTo(0.0);
        assertThat(StatsService.computeDotsScore(500.0, 0.0)).isEqualTo(0.0);

        // 500 kg total @ 80 kg BW -> ~344.8 DOTS
        assertThat(StatsService.computeDotsScore(500.0, 80.0)).isCloseTo(344.8, within(1.0));
        // Lighter athlete moving the same total must score higher DOTS
        double dots70 = StatsService.computeDotsScore(500.0, 70.0);
        double dots100 = StatsService.computeDotsScore(500.0, 100.0);
        assertThat(dots70).isGreaterThan(dots100);
        // Clamped extremes never produce NaN or negative values
        assertThat(StatsService.computeDotsScore(400.0, 25.0)).isGreaterThan(0.0);
        assertThat(StatsService.computeDotsScore(800.0, 280.0)).isGreaterThan(0.0);
    }

    @Test
    void bigSixLiftMatcherRecognizesExactLiftsAndRejectsAccessoryVariants() {
        assertThat(StatsService.matchBigSixLiftKey("Sentadilla")).isEqualTo("SQUAT");
        assertThat(StatsService.matchBigSixLiftKey("Back Squat")).isEqualTo("SQUAT");
        assertThat(StatsService.matchBigSixLiftKey("Sentadilla Búlgara")).isNull();
        assertThat(StatsService.matchBigSixLiftKey("Sentadilla Hack")).isNull();
        assertThat(StatsService.matchBigSixLiftKey("Sentadilla Frontal")).isNull();

        assertThat(StatsService.matchBigSixLiftKey("Press Banca")).isEqualTo("BENCH");
        assertThat(StatsService.matchBigSixLiftKey("Press de banca")).isEqualTo("BENCH");
        assertThat(StatsService.matchBigSixLiftKey("Press Banca Mancuernas")).isNull();
        assertThat(StatsService.matchBigSixLiftKey("Press Inclinado Mancuernas")).isNull();

        assertThat(StatsService.matchBigSixLiftKey("Peso Muerto Convencional")).isEqualTo("DEADLIFT");
        assertThat(StatsService.matchBigSixLiftKey("Peso muerto")).isEqualTo("DEADLIFT");
        assertThat(StatsService.matchBigSixLiftKey("Peso Muerto Rumano")).isNull();

        assertThat(StatsService.matchBigSixLiftKey("Press Militar")).isEqualTo("OHP");
        assertThat(StatsService.matchBigSixLiftKey("Press Militar Mancuernas")).isNull();
        assertThat(StatsService.matchBigSixLiftKey("Overhead Press Machine")).isNull();
        assertThat(StatsService.matchBigSixLiftKey("Remo con Barra")).isEqualTo("ROW");
        assertThat(StatsService.matchBigSixLiftKey("Dominadas")).isEqualTo("PULL_UP");
        assertThat(StatsService.matchBigSixLiftKey("Dominadas Asistidas")).isNull();
        assertThat(StatsService.matchBigSixLiftKey("Assisted Pull-Up")).isNull();
        assertThat(StatsService.matchBigSixLiftKey("Curl con Barra")).isNull();
    }
}
