package com.carvigym.api.common.util;

import com.carvigym.api.ranking.entity.Rank;

public final class RankCalculator {

    private RankCalculator() {}

    public static int calculateRankPoints(double best1RM, double p99Best1RM,
                                          double monthlyVolume, double p99MonthlyVolume,
                                          int daysTrainedThisMonth) {
        double best1RMNormalized = p99Best1RM > 0 ? (best1RM / p99Best1RM) * 1000 : 0;
        double volumeNormalized = p99MonthlyVolume > 0 ? (monthlyVolume / p99MonthlyVolume) * 1000 : 0;
        double consistency = Math.min((daysTrainedThisMonth / 12.0) * 1000, 1000);

        return (int) (best1RMNormalized * 0.5 + volumeNormalized * 0.3 + consistency * 0.2);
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
