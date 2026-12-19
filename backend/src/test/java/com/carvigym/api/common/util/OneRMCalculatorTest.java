package com.carvigym.api.common.util;

import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class OneRMCalculatorTest {

    @Test
    void calculate_singleRep_returnsWeight() {
        assertEquals(100.0, OneRMCalculator.calculate(100, 1));
    }

    @Test
    void calculate_multipleReps_appliesEpleyFormula() {
        // 80 * (1 + 10/30) = 80 * 1.3333 = 106.666...
        assertEquals(80 * (1 + 10 / 30.0), OneRMCalculator.calculate(80, 10), 0.001);
    }

    @Test
    void calculate_fiveReps() {
        // 100 * (1 + 5/30) = 100 * 1.1666 = 116.666...
        assertEquals(100 * (1 + 5 / 30.0), OneRMCalculator.calculate(100, 5), 0.001);
    }

    @Test
    void calculate_zeroWeight_returnsRepsAsScore() {
        assertEquals(8, OneRMCalculator.calculate(0, 8));
    }

    @Test
    void calculate_zeroReps_returnsZero() {
        assertEquals(0, OneRMCalculator.calculate(100, 0));
    }

    @Test
    void calculate_negativeReps_returnsZero() {
        assertEquals(0, OneRMCalculator.calculate(100, -1));
    }

    @Test
    void calculate_negativeWeight_returnsZero() {
        assertEquals(0, OneRMCalculator.calculate(-50, 5));
    }
}
