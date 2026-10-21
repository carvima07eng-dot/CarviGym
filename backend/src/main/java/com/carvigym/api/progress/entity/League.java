package com.carvigym.api.progress.entity;

/** Weekly XP leagues, lowest first. Users move one tier per week at most. */
public enum League {
    BRONZE, SILVER, GOLD, SAPPHIRE, RUBY, EMERALD, DIAMOND;

    public boolean isTop() {
        return this == DIAMOND;
    }

    public boolean isBottom() {
        return this == BRONZE;
    }

    public League up() {
        return isTop() ? this : values()[ordinal() + 1];
    }

    public League down() {
        return isBottom() ? this : values()[ordinal() - 1];
    }
}
