package com.carvigym.api.program.entity;

public enum ProgramGoal {
    HYPERTROPHY("Hipertrofia"),
    STRENGTH("Fuerza Máxima"),
    FAT_LOSS("Pérdida de Grasa"),
    ATHLETIC("Rendimiento Atlético"),
    POWERBUILDING("Powerbuilding");

    private final String labelEs;

    ProgramGoal(String labelEs) {
        this.labelEs = labelEs;
    }

    public String getLabelEs() {
        return labelEs;
    }
}
