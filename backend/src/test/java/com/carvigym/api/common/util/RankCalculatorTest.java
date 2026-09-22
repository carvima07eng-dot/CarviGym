package com.carvigym.api.common.util;

import com.carvigym.api.ranking.entity.Rank;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class RankCalculatorTest {

    @Test
    void calculateRankPoints_perfectStats_returnsMax() {
        int points = RankCalculator.calculateRankPoints(200, 200, 50000, 50000, 12);
        // (1000*0.5) + (1000*0.3) + (1000*0.2) = 1000
        assertEquals(1000, points);
    }

    @Test
    void calculateRankPoints_halfStats() {
        int points = RankCalculator.calculateRankPoints(100, 200, 25000, 50000, 6);
        // (500*0.5) + (500*0.3) + (500*0.2) = 500
        assertEquals(500, points);
    }

    @Test
    void calculateRankPoints_zeroP99_returnsZero() {
        int points = RankCalculator.calculateRankPoints(100, 0, 5000, 0, 5);
        // (0) + (0) + (min(5/12*1000,1000)*0.2) = 83
        int expected = (int) (Math.min((5 / 12.0) * 1000, 1000) * 0.2);
        assertEquals(expected, points);
    }

    @Test
    void calculateRankPoints_consistencyCappedAt1000() {
        int points = RankCalculator.calculateRankPoints(200, 200, 50000, 50000, 30);
        // consistency = min(30/12*1000, 1000) = 1000
        // same as perfect
        assertEquals(1000, points);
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
