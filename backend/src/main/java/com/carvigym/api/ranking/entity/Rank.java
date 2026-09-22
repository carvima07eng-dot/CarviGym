package com.carvigym.api.ranking.entity;

import lombok.Getter;

@Getter
public enum Rank {
    BRONZE_1(0),
    BRONZE_2(100),
    BRONZE_3(200),
    SILVER_1(400),
    SILVER_2(600),
    SILVER_3(800),
    GOLD_1(1100),
    GOLD_2(1400),
    GOLD_3(1700),
    PLATINUM_1(2100),
    PLATINUM_2(2500),
    PLATINUM_3(3000),
    DIAMOND(4000),
    ELITE(5500);

    private final int minPoints;

    Rank(int minPoints) {
        this.minPoints = minPoints;
    }
}
