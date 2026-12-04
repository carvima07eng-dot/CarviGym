package com.carvigym.api.common.util;

import com.carvigym.api.ranking.entity.Rank;

public final class RankCalculator {

    public static final double MAX_RANK_POINTS = 6000.0;

    private RankCalculator() {}

    public static int calculateRankPoints(double best1RM, double p99Best1RM,
                                          double monthlyVolume, double p99MonthlyVolume,
                                          int daysTrainedThisMonth) {
        double strengthRatio = p99Best1RM > 0
                ? Math.min(Math.max(best1RM, 0.0) / p99Best1RM, 1.0)
                : 0.0;
        double volumeRatio = p99MonthlyVolume > 0
                ? Math.min(Math.max(monthlyVolume, 0.0) / p99MonthlyVolume, 1.0)
                : 0.0;
        double consistencyRatio = Math.min(Math.max(daysTrainedThisMonth, 0) / 12.0, 1.0);

        double combined = strengthRatio * 0.5 + volumeRatio * 0.3 + consistencyRatio * 0.2;
        return (int) Math.round(combined * combined * MAX_RANK_POINTS);
    }

    public static Rank getRankFromPoints(int points) {
        Rank[] ranks = Rank.values();
        Rank result = Rank.BRONZE_1;
        for (Rank rank : ranks) {
            if (points >= rank.getMinPoints()) {
                result = rank;
            } else {
                break;
            }
        }
        return result;
    }
}
