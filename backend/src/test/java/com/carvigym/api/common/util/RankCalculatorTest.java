package com.carvigym.api.common.util;

import com.carvigym.api.ranking.entity.Rank;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class RankCalculatorTest {

    @Test
    void calculateRankPoints_perfectStats_returnsMaxAndElite() {
        int points = RankCalculator.calculateRankPoints(200, 200, 50000, 50000, 12);
        assertEquals(6000, points);
        assertEquals(Rank.ELITE, RankCalculator.getRankFromPoints(points));
    }

    @Test
    void calculateRankPoints_halfStats_reachesGold() {
        int points = RankCalculator.calculateRankPoints(100, 200, 25000, 50000, 6);
        // combined = 0.5 -> 0.5^2 * 6000 = 1500 (GOLD_2)
        assertEquals(1500, points);
        assertEquals(Rank.GOLD_2, RankCalculator.getRankFromPoints(points));
    }

    @Test
    void calculateRankPoints_highStats_reachPlatinumAndDiamond() {
        int platPoints = RankCalculator.calculateRankPoints(150, 200, 37500, 50000, 9);
        assertEquals(3375, platPoints);
        assertEquals(Rank.PLATINUM_3, RankCalculator.getRankFromPoints(platPoints));

        int diamondPoints = RankCalculator.calculateRankPoints(170, 200, 42500, 50000, 11);
        assertEquals(Rank.DIAMOND, RankCalculator.getRankFromPoints(diamondPoints));
    }

    @Test
    void calculateRankPoints_zeroP99_usesConsistencyOnly() {
        int points = RankCalculator.calculateRankPoints(100, 0, 5000, 0, 5);
        double combined = (5.0 / 12.0) * 0.2;
        int expected = (int) Math.round(combined * combined * RankCalculator.MAX_RANK_POINTS);
        assertEquals(expected, points);
    }

    @Test
    void calculateRankPoints_consistencyCappedAtMax() {
        int points = RankCalculator.calculateRankPoints(200, 200, 50000, 50000, 30);
        assertEquals(6000, points);
    }

    @Test
    void calculateRankPoints_negativeInputsAreClampedToZero() {
        int points = RankCalculator.calculateRankPoints(-10, 200, -100, 50000, -3);
        assertEquals(0, points);
    }

    @Test
    void getRankFromPoints_zero_returnsBronze1() {
        assertEquals(Rank.BRONZE_1, RankCalculator.getRankFromPoints(0));
    }

    @Test
    void getRankFromPoints_100_returnsBronze2() {
        assertEquals(Rank.BRONZE_2, RankCalculator.getRankFromPoints(100));
    }

    @Test
    void getRankFromPoints_5500_returnsElite() {
        assertEquals(Rank.ELITE, RankCalculator.getRankFromPoints(5500));
    }

    @Test
    void getRankFromPoints_10000_returnsElite() {
        assertEquals(Rank.ELITE, RankCalculator.getRankFromPoints(10000));
    }

    @Test
    void getRankFromPoints_3999_returnsPlatinum3() {
        assertEquals(Rank.PLATINUM_3, RankCalculator.getRankFromPoints(3999));
    }

    @Test
    void getRankFromPoints_4000_returnsDiamond() {
        assertEquals(Rank.DIAMOND, RankCalculator.getRankFromPoints(4000));
    }
}
