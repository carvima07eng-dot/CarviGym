package com.carvigym.api;

import com.carvigym.api.coach.dto.SpotterChatRequest;
import com.carvigym.api.coach.dto.SpotterChatResponse;
import com.carvigym.api.coach.service.SpotterLocalCoach;
import com.carvigym.api.common.util.OneRMCalculator;
import com.carvigym.api.gamification.service.StreakService;
import com.carvigym.api.organization.service.OrganizationAccessGuard;
import com.carvigym.api.organization.service.OrganizationService;
import com.carvigym.api.wellness.entity.DailyWellnessLog;
import com.carvigym.api.wellness.service.WellnessService;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

class SpotterAndWellnessRulesTest {

    @Test
    void wellnessReadinessHasNoBreakfastPenaltyCliffAndNoZeroHourSleepParadox() {
        // Unlogged day starts at neutral 70
        DailyWellnessLog unlogged = DailyWellnessLog.builder()
                .wellbeingCheckInLogged(false)
                .sleepHours(0.0).energyLevel(3).stressLevel(2).proteinG(0).proteinTargetG(155)
                .waterMl(0).waterTargetMl(2800).build();
        assertThat(WellnessService.computeReadinessScore(unlogged)).isEqualTo(70);

        // Strictly monotonic with sleep hours: 0h < 4h < 6h < 7.5h < 8h (zero 0h paradox!)
        int r0 = WellnessService.computeReadinessScore(DailyWellnessLog.builder()
                .wellbeingCheckInLogged(true).sleepHours(0.0).energyLevel(3).stressLevel(3).sorenessLevel(2).build());
        int r4 = WellnessService.computeReadinessScore(DailyWellnessLog.builder()
                .wellbeingCheckInLogged(true).sleepHours(4.0).energyLevel(3).stressLevel(3).sorenessLevel(2).build());
        int r6 = WellnessService.computeReadinessScore(DailyWellnessLog.builder()
                .wellbeingCheckInLogged(true).sleepHours(6.0).energyLevel(3).stressLevel(3).sorenessLevel(2).build());
        int r75 = WellnessService.computeReadinessScore(DailyWellnessLog.builder()
                .wellbeingCheckInLogged(true).sleepHours(7.5).energyLevel(3).stressLevel(3).sorenessLevel(2).build());
        int r8 = WellnessService.computeReadinessScore(DailyWellnessLog.builder()
                .wellbeingCheckInLogged(true).sleepHours(8.0).energyLevel(3).stressLevel(3).sorenessLevel(2).build());
        assertThat(r0).isLessThan(r4);
        assertThat(r4).isLessThan(r6);
        assertThat(r6).isLessThan(r75);
        assertThat(r75).isLessThan(r8);

        // Breakfast (adding 25g protein / 450 kcal) NEVER lowers readiness score!
        DailyWellnessLog beforeBreakfast = DailyWellnessLog.builder()
                .wellbeingCheckInLogged(true).sleepHours(7.5).energyLevel(4).stressLevel(2)
                .caloriesConsumed(0).proteinG(0).proteinTargetG(160).waterMl(250).waterTargetMl(2800).build();
        DailyWellnessLog afterBreakfast = DailyWellnessLog.builder()
                .wellbeingCheckInLogged(true).sleepHours(7.5).energyLevel(4).stressLevel(2)
                .caloriesConsumed(450).proteinG(25).proteinTargetG(160).waterMl(250).waterTargetMl(2800).build();
        assertThat(WellnessService.computeReadinessScore(afterBreakfast))
                .isGreaterThanOrEqualTo(WellnessService.computeReadinessScore(beforeBreakfast));

        // Unified readiness tiers
        assertThat(WellnessService.readinessLabel(80)).contains("Óptimo");
        assertThat(WellnessService.readinessLabel(60)).contains("Buen estado");
        assertThat(WellnessService.readinessLabel(45)).contains("Moderado");
        assertThat(WellnessService.readinessLabel(44)).contains("Fatiga alta");
    }

    @Test
    void wellnessRecommendedTargetsClampExtremeWeightsInsteadOfSnappingTo75Kg() {
        WellnessService.MacroTargets light = WellnessService.recommendedTargets("GENERAL", 30.0);
        WellnessService.MacroTargets at40 = WellnessService.recommendedTargets("GENERAL", 40.0);
        assertThat(light).isEqualTo(at40);

        WellnessService.MacroTargets heavy = WellnessService.recommendedTargets("HYPERTROPHY", 210.0);
        WellnessService.MacroTargets at160 = WellnessService.recommendedTargets("HYPERTROPHY", 160.0);
        assertThat(heavy).isEqualTo(at160);
        assertThat(heavy.calories()).isGreaterThan(5000);
    }

    @Test
    void twoOfThreeWellnessHabitsQualifyForRestDayStreakFreeze() {
        DailyWellnessLog onlyOne = DailyWellnessLog.builder()
                .wellbeingCheckInLogged(true).waterMl(500).waterTargetMl(2800)
                .proteinG(40).proteinTargetG(150).steps(3000).build();
        assertThat(StreakService.meetsWellnessFreezeHabits(onlyOne)).isFalse();

        DailyWellnessLog checkinAndWater = DailyWellnessLog.builder()
                .wellbeingCheckInLogged(true).waterMl(2800).waterTargetMl(2800)
                .proteinG(40).proteinTargetG(150).steps(3000).build();
        assertThat(StreakService.meetsWellnessFreezeHabits(checkinAndWater)).isTrue();

        DailyWellnessLog waterAndSteps = DailyWellnessLog.builder()
                .wellbeingCheckInLogged(false).waterMl(3000).waterTargetMl(2800)
                .proteinG(0).proteinTargetG(150).steps(8500).build();
        assertThat(StreakService.meetsWellnessFreezeHabits(waterAndSteps)).isTrue();
    }

    @Test
    void oneRMCalculatorCapsEpleyAt15Reps() {
        assertThat(OneRMCalculator.calculate(100.0, 15)).isEqualTo(150.0);
        assertThat(OneRMCalculator.calculate(100.0, 30)).isEqualTo(150.0);
        assertThat(OneRMCalculator.calculate(100.0, 100)).isEqualTo(150.0);
    }

    @Test
    void spotterLocalCoachWordBoundariesRuleOrderJointPainAndProfilesWorkCorrectly() {
        // "¿Bajo peso?" MUST route to load/velocity advice, NOT squat depth!
        SpotterChatRequest loadReq = new SpotterChatRequest();
        loadReq.setQuestion("¿Bajo peso en la siguiente serie?");
        loadReq.setExerciseName("Sentadilla");
        loadReq.setProfile("squat");
        loadReq.setReps(5);
        loadReq.setFormScore(85);
        loadReq.setMinAngleReached(115.0);
        loadReq.setAvgVelocity(0.45);
        loadReq.setVelocityLossPct(35.0);
        loadReq.setEstimatedRir(1);
        SpotterChatResponse loadResp = SpotterLocalCoach.answer(loadReq);
        assertThat(loadResp.getReply().toLowerCase()).contains("velocidad", "peso");
        assertThat(loadResp.getReply()).doesNotContain("115 grados");

        // "trabajo" must NOT match "bajo" (depth); "normal" must NOT match "mal"; "cincuenta" must NOT match "cuenta"
        SpotterChatRequest boundaryReq = new SpotterChatRequest();
        boundaryReq.setQuestion("Hoy el trabajo se siente normal con cincuenta");
        boundaryReq.setExerciseName("Press Banca");
        boundaryReq.setProfile("press");
        boundaryReq.setReps(3);
        boundaryReq.setFormScore(91);
        boundaryReq.setMinAngleReached(108.0);
        SpotterChatResponse boundaryResp = SpotterLocalCoach.answer(boundaryReq);
        assertThat(boundaryResp.getReply()).doesNotContain("108 grados");

        // Joint-aware pain cues return PAUSE
        SpotterChatRequest lumbarPain = new SpotterChatRequest();
        lumbarPain.setQuestion("Siento un pinchazo fuerte en el lumbar");
        lumbarPain.setExerciseName("Peso Muerto");
        lumbarPain.setProfile("deadlift");
        SpotterChatResponse lumbarResp = SpotterLocalCoach.answer(lumbarPain);
        assertThat(lumbarResp.getSuggestedAction()).isEqualTo("PAUSE");
        assertThat(lumbarResp.getReply().toLowerCase()).contains("para", "lumbar");

        // Deadlift & pull depth profiles
        SpotterChatRequest dlDepth = new SpotterChatRequest();
        dlDepth.setQuestion("¿Voy bien de profundidad?");
        dlDepth.setProfile("deadlift");
        dlDepth.setReps(3);
        dlDepth.setMinAngleReached(98.0);
        assertThat(SpotterLocalCoach.answer(dlDepth).getReply().toLowerCase()).contains("bisagra", "98");

        SpotterChatRequest pullDepth = new SpotterChatRequest();
        pullDepth.setQuestion("¿Llego bien en el recorrido?");
        pullDepth.setProfile("pull");
        pullDepth.setReps(4);
        pullDepth.setMinAngleReached(78.0);
        assertThat(SpotterLocalCoach.answer(pullDepth).getReply().toLowerCase()).contains("tracción", "78");
    }

    @Test
    void passTokenExtractionHandlesSpanishHidScannerDelimitersAndCsvFormulaInjectionIsNeutralized() {
        assertThat(OrganizationService.extractPassToken("CGPASS:GYM-AB123:tok123456")).isEqualTo("TOK123456");
        assertThat(OrganizationService.extractPassToken("CGPASSñGYM-AB123ñtok123456")).isEqualTo("TOK123456");
        assertThat(OrganizationService.extractPassToken("CGPASS;GYM-AB123;tok123456")).isEqualTo("TOK123456");
        assertThat(OrganizationService.extractPassToken("  rawtoken  ")).isEqualTo("RAWTOKEN");

        assertThat(OrganizationAccessGuard.csvCell("=CMD|' /C calc'!A0")).isEqualTo("\"'=CMD|' /C calc'!A0\"");
        assertThat(OrganizationAccessGuard.csvCell("+1+1")).isEqualTo("\"'+1+1\"");
        assertThat(OrganizationAccessGuard.csvCell("-2+3")).isEqualTo("\"'-2+3\"");
        assertThat(OrganizationAccessGuard.csvCell("@SUM(A1:A2)")).isEqualTo("\"'@SUM(A1:A2)\"");
        assertThat(OrganizationAccessGuard.csvCell("Club \"Pro\"\nMadrid")).isEqualTo("\"Club \"\"Pro\"\" Madrid\"");
    }
}
