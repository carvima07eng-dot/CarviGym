package com.carvigym.api.stats.service;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.entity.ExerciseCategory;
import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.exercise.repository.ExerciseRepository;
import com.carvigym.api.stats.dto.BiomechanicsDTO;
import com.carvigym.api.stats.dto.MuscleRecoveryDTO;
import com.carvigym.api.stats.dto.RecoveryDTO;
import com.carvigym.api.stats.dto.RecoverySummaryDTO;
import com.carvigym.api.stats.dto.SuggestedExerciseDTO;
import com.carvigym.api.stats.dto.WorkoutSuggestionDTO;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.wellness.repository.DailyWellnessLogRepository;
import com.carvigym.api.wellness.service.WellnessService;
import com.carvigym.api.workout.entity.SetType;
import com.carvigym.api.workout.entity.WorkoutSet;
import com.carvigym.api.workout.repository.WorkoutSetRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Duration;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.*;
import java.util.stream.Collectors;

import static com.carvigym.api.exercise.entity.MuscleGroup.*;

/**
 * Estimates how recovered each muscle is from the sets trained recently and suggests what to
 * train today. Each working set adds fatigue (subtly weighted by RPE/FAILURE) that decays exponentially;
 * small muscles recover faster.
 */
@Service
@RequiredArgsConstructor
public class RecoveryService {

    /** Fatigue points per fresh set: eight hard sets right now leave a muscle at 0% recovery. */
    static final double FATIGUE_PER_SET = 12.5;
    /** Below this much fatigue a muscle counts as fresh (>= 85% recovery). */
    static final double FRESH_FATIGUE = 15;
    /** Below this much fatigue a muscle counts as fully recovered (>= 98% recovery). */
    static final double FULL_FATIGUE = 2.0;
    static final int WINDOW_HOURS = 120;
    static final int BIOMECHANICS_WINDOW_DAYS = 14;
    static final int DELOAD_SHIELD_DAYS = 7;
    static final int DELOAD_COOLDOWN_DAYS = 21;

    private static final Set<MuscleGroup> PUSH_MUSCLES = EnumSet.of(CHEST, SHOULDERS, TRICEPS);
    private static final Set<MuscleGroup> PULL_MUSCLES = EnumSet.of(BACK, LATS, BICEPS, TRAPS);
    private static final Set<MuscleGroup> UPPER_MUSCLES = EnumSet.of(
            CHEST, BACK, LATS, SHOULDERS, BICEPS, TRICEPS, TRAPS, FOREARMS);
    private static final Set<MuscleGroup> LOWER_MUSCLES = EnumSet.of(
            QUADRICEPS, HAMSTRINGS, GLUTES, CALVES);

    private static final Map<MuscleGroup, String> NAMES = Map.ofEntries(
            Map.entry(CHEST, "pecho"), Map.entry(BACK, "espalda"), Map.entry(SHOULDERS, "hombros"),
            Map.entry(BICEPS, "bíceps"), Map.entry(TRICEPS, "tríceps"), Map.entry(FOREARMS, "antebrazos"),
            Map.entry(QUADRICEPS, "cuádriceps"), Map.entry(HAMSTRINGS, "isquios"), Map.entry(GLUTES, "glúteos"),
            Map.entry(CALVES, "gemelos"), Map.entry(ABS, "abdomen"), Map.entry(CORE, "core"),
            Map.entry(TRAPS, "trapecio"), Map.entry(LATS, "dorsales"));

    private record Slot(MuscleGroup muscle, int exercises) {}
    private record WeightedSetAge(double hoursAgo, double weight) {}

    private record Template(String type, String title, List<Slot> slots) {
        List<MuscleGroup> muscles() {
            return slots.stream().map(Slot::muscle).collect(Collectors.toList());
        }
    }

    private static final List<Template> TEMPLATES = List.of(
            new Template("PUSH", "Empuje", List.of(new Slot(CHEST, 2), new Slot(SHOULDERS, 1), new Slot(TRICEPS, 1))),
            new Template("PULL", "Tirón", List.of(new Slot(BACK, 2), new Slot(LATS, 1), new Slot(BICEPS, 1),
                    new Slot(TRAPS, 1))),
            new Template("LEGS", "Pierna", List.of(new Slot(QUADRICEPS, 2), new Slot(HAMSTRINGS, 1),
                    new Slot(GLUTES, 1), new Slot(CALVES, 1))),
            new Template("ARMS_CORE", "Brazos y core", List.of(new Slot(BICEPS, 1), new Slot(TRICEPS, 1),
                    new Slot(FOREARMS, 1), new Slot(ABS, 2))));

    private final WorkoutSetRepository workoutSetRepository;
    private final ExerciseRepository exerciseRepository;
    private final UserRepository userRepository;
    private final DailyWellnessLogRepository wellnessLogRepository;

    /** Hours for a muscle's fatigue to fall to 1/e; bigger muscles take longer. */
    static double tau(MuscleGroup muscle) {
        return switch (muscle) {
            case CHEST, BACK, LATS, QUADRICEPS, HAMSTRINGS, GLUTES -> 40;
            case SHOULDERS, TRAPS -> 32;
            default -> 24;
        };
    }

    static double setFatigueWeight(WorkoutSet set) {
        if (set == null) return 1.0;
        if (set.getSetType() == SetType.FAILURE) {
            return 1.2;
        }
        Double rpe = set.getRpe();
        if (rpe != null) {
            if (rpe >= 9.5) return 1.2;
            if (rpe <= 6.5) return 0.75;
        }
        return 1.0;
    }

    /** Uncapped fatigue load used to calculate realistic recovery hours for high-volume sessions. */
    static double rawFatigue(MuscleGroup muscle, Collection<Double> hoursAgo) {
        double load = 0;
        for (double h : hoursAgo) load += Math.exp(-Math.max(h, 0) / tau(muscle));
        return load * FATIGUE_PER_SET;
    }

    private static double rawWeightedFatigue(MuscleGroup muscle, Collection<WeightedSetAge> sets) {
        double load = 0;
        for (WeightedSetAge s : sets) {
            load += s.weight() * Math.exp(-Math.max(s.hoursAgo(), 0) / tau(muscle));
        }
        return load * FATIGUE_PER_SET;
    }

    /** Fatigue of a muscle given how many hours ago each of its sets was done, capped at 100. */
    static double fatigue(MuscleGroup muscle, Collection<Double> hoursAgo) {
        return Math.min(100, rawFatigue(muscle, hoursAgo));
    }

    static int hoursUntilFresh(MuscleGroup muscle, double fatigue) {
        if (fatigue <= FRESH_FATIGUE) return 0;
        return (int) Math.ceil(tau(muscle) * Math.log(fatigue / FRESH_FATIGUE));
    }

    static int hoursUntilFull(MuscleGroup muscle, double fatigue) {
        if (fatigue <= FULL_FATIGUE) return 0;
        return (int) Math.ceil(tau(muscle) * Math.log(fatigue / FULL_FATIGUE));
    }

    /** Computes consistent hoursUntilFresh aligned with rounded recovery percentage (85% == FRESH -> 0h). */
    public static int consistentHoursUntilFresh(MuscleGroup muscle, double rawFatigue, int roundedRecovery) {
        if (roundedRecovery >= 85) return 0;
        return hoursUntilFresh(muscle, rawFatigue);
    }

    static String status(int recovery) {
        if (recovery >= 85) return "FRESH";
        if (recovery >= 50) return "RECOVERING";
        return "FATIGUED";
    }

    @Transactional(readOnly = true)
    public RecoveryDTO getRecovery(Long userId) {
        return computeRecovery(userId, LocalDateTime.now(), true);
    }

    @Transactional(readOnly = true)
    public RecoveryDTO getRecovery(Long userId, boolean includeWellness) {
        return computeRecovery(userId, LocalDateTime.now(), includeWellness);
    }

    @Transactional
    public BiomechanicsDTO activateDeloadShield(Long userId) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));
        LocalDate today = LocalDate.now();
        if (user.getDeloadShieldUntil() != null && !today.isAfter(user.getDeloadShieldUntil())) {
            throw new BadRequestException("Ya tienes el Escudo de Descarga activo hasta el " + user.getDeloadShieldUntil());
        }
        if (user.getDeloadShieldLastUsed() != null) {
            LocalDate nextAvailable = user.getDeloadShieldLastUsed().plusDays(DELOAD_COOLDOWN_DAYS);
            if (today.isBefore(nextAvailable)) {
                long daysLeft = ChronoUnit.DAYS.between(today, nextAvailable);
                throw new BadRequestException("El Escudo de Descarga estará disponible de nuevo en " + daysLeft + " días");
            }
        }
        user.setDeloadShieldLastUsed(today);
        user.setDeloadShieldUntil(today.plusDays(DELOAD_SHIELD_DAYS - 1L));
        userRepository.save(user);
        return computeRecovery(userId, LocalDateTime.now()).getBiomechanics();
    }

    RecoveryDTO computeRecovery(Long userId, LocalDateTime now) {
        return computeRecovery(userId, now, true);
    }

    RecoveryDTO computeRecovery(Long userId, LocalDateTime now, boolean includeWellness) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));

        Map<MuscleGroup, List<WeightedSetAge>> setsByMuscle = new EnumMap<>(MuscleGroup.class);
        List<WorkoutSet> recent14d = workoutSetRepository.findByUserSince(userId, now.minusDays(BIOMECHANICS_WINDOW_DAYS));
        int pushSets = 0;
        int pullSets = 0;
        int upperSets = 0;
        int lowerSets = 0;
        int setsLast7Days = 0;

        for (WorkoutSet s : recent14d) {
            if (s.getCompletedAt() == null || !s.isWorkingSet()) continue;
            double hours = Duration.between(s.getCompletedAt(), now).toMinutes() / 60.0;
            MuscleGroup mg = s.getExercise().getMuscleGroup();
            if (hours <= WINDOW_HOURS) {
                setsByMuscle.computeIfAbsent(mg, m -> new ArrayList<>())
                        .add(new WeightedSetAge(hours, setFatigueWeight(s)));
            }
            if (hours <= 168.0) {
                setsLast7Days++;
            }
            if (PUSH_MUSCLES.contains(mg)) pushSets++;
            if (PULL_MUSCLES.contains(mg)) pullSets++;
            if (UPPER_MUSCLES.contains(mg)) upperSets++;
            if (LOWER_MUSCLES.contains(mg)) lowerSets++;
        }
        Map<MuscleGroup, LocalDateTime> lastTrained = new EnumMap<>(MuscleGroup.class);
        for (Object[] row : workoutSetRepository.findLastTrainedByMuscle(userId)) {
            lastTrained.put((MuscleGroup) row[0], (LocalDateTime) row[1]);
        }

        Map<MuscleGroup, Integer> recovery = new EnumMap<>(MuscleGroup.class);
        List<MuscleRecoveryDTO> muscles = new ArrayList<>();
        int readyMuscles = 0;
        int recoveringSoonMuscles = 0;
        int fatiguedMuscles = 0;
        ZoneId zoneId = ZoneId.systemDefault();

        for (MuscleGroup m : MuscleGroup.values()) {
            List<WeightedSetAge> weighted = setsByMuscle.getOrDefault(m, List.of());
            double raw = rawWeightedFatigue(m, weighted);
            double f = Math.min(100, raw);
            int r = (int) Math.round(100 - f);
            String st = status(r);
            if ("FRESH".equals(st)) readyMuscles++;
            else if ("RECOVERING".equals(st)) recoveringSoonMuscles++;
            else fatiguedMuscles++;

            // Prevent rounding contradiction where raw = 15.4 rounds to 85% FRESH yet reports >0h until fresh
            int hoursFresh = consistentHoursUntilFresh(m, raw, r);
            int hoursFull = r >= 98 ? 0 : Math.max(hoursFresh, hoursUntilFull(m, raw));
            String readyAtIso = now.plusHours(hoursFresh).atZone(zoneId).toInstant()
                    .truncatedTo(ChronoUnit.SECONDS).toString();

            recovery.put(m, r);
            muscles.add(MuscleRecoveryDTO.builder()
                    .muscleGroup(m.name())
                    .recovery(r)
                    .status(st)
                    .hoursUntilFresh(hoursFresh)
                    .hoursUntilFull(hoursFull)
                    .readyAtIso(readyAtIso)
                    .recentSets((int) weighted.stream().filter(w -> w.hoursAgo() <= 72).count())
                    .lastTrainedAt(lastTrained.get(m))
                    .build());
        }
        int overall = (int) Math.round(recovery.values().stream().mapToInt(Integer::intValue).average().orElse(100));
        BiomechanicsDTO biomechanics = buildBiomechanics(
                user, now.toLocalDate(), overall, pushSets, pullSets, upperSets, lowerSets, setsLast7Days);

        Integer todayReadiness = includeWellness
                ? wellnessLogRepository.findByUserIdAndLogDate(userId, now.toLocalDate())
                        .filter(l -> Boolean.TRUE.equals(l.getWellbeingCheckInLogged()))
                        .map(WellnessService::computeReadinessScore)
                        .orElse(null)
                : null;

        return RecoveryDTO.builder()
                .overall(overall)
                .readinessSummary(RecoverySummaryDTO.builder()
                        .readyMuscles(readyMuscles)
                        .recoveringSoonMuscles(recoveringSoonMuscles)
                        .fatiguedMuscles(fatiguedMuscles)
                        .build())
                .muscles(muscles)
                .suggestion(suggest(user, recovery, lastTrained, now, biomechanics.isDeloadShieldActive(), todayReadiness))
                .biomechanics(biomechanics)
                .build();
    }

    static BiomechanicsDTO buildBiomechanics(User user, LocalDate today, int overallRecovery,
                                             int pushSets, int pullSets, int upperSets,
                                             int lowerSets, int setsLast7Days) {
        double pushPullRatio = pullSets > 0
                ? Math.round(((double) pushSets / pullSets) * 100.0) / 100.0
                : (pushSets > 0 ? pushSets : 1.0);
        double upperLowerRatio = lowerSets > 0
                ? Math.round(((double) upperSets / lowerSets) * 100.0) / 100.0
                : (upperSets > 0 ? upperSets : 1.0);

        List<String> alerts = new ArrayList<>();
        double penalty = 0.0;

        if (pushSets + pullSets >= 6) {
            if (pushSets > pullSets * 1.65) {
                alerts.add("Desequilibrio Empuje/Tirón (" + pushSets + " vs " + pullSets
                        + " series en 14d): riesgo de sobrecarga anterior de hombro. Añade remos o jalones.");
                penalty += Math.min(35.0, (pushPullRatio - 1.3) * 18.0);
            } else if (pullSets > pushSets * 1.85) {
                alerts.add("Alta dominancia de Tirón vs Empuje (" + pullSets + " vs " + pushSets
                        + " series en 14d). Equilibra con press o fondos.");
                penalty += Math.min(25.0, ((double) pullSets / Math.max(1, pushSets) - 1.5) * 15.0);
            }
        }
        if (upperSets + lowerSets >= 8) {
            if (upperSets > lowerSets * 2.3) {
                alerts.add("Tren superior domina sobre pierna (" + upperSets + " vs " + lowerSets
                        + " series en 14d). Prioriza una sesión de tren inferior.");
                penalty += Math.min(35.0, (upperLowerRatio - 1.8) * 14.0);
            } else if (lowerSets > upperSets * 2.3) {
                alerts.add("Carga muy alta en tren inferior (" + lowerSets + " vs " + upperSets
                        + " series en 14d). Vigila fatiga lumbar y de cadera.");
                penalty += Math.min(25.0, ((double) lowerSets / Math.max(1, upperSets) - 1.8) * 12.0);
            }
        }

        boolean deloadRecommended = overallRecovery < 55 || setsLast7Days >= 85;
        boolean shieldActive = user.getDeloadShieldUntil() != null && !today.isAfter(user.getDeloadShieldUntil());
        int cooldownDays = 0;
        if (!shieldActive && user.getDeloadShieldLastUsed() != null) {
            LocalDate nextAvailable = user.getDeloadShieldLastUsed().plusDays(DELOAD_COOLDOWN_DAYS);
            if (today.isBefore(nextAvailable)) {
                cooldownDays = (int) ChronoUnit.DAYS.between(today, nextAvailable);
            }
        }
        if (deloadRecommended && !shieldActive) {
            alerts.add("Fatiga acumulada alta (" + setsLast7Days
                    + " series en 7d). Activa el Escudo de Descarga 7 días para supercompensar sin perder racha ni liga.");
        }

        int balanceScore = (int) Math.max(0, Math.min(100, Math.round(100.0 - penalty)));

        return BiomechanicsDTO.builder()
                .pushSets(pushSets)
                .pullSets(pullSets)
                .pushPullRatio(pushPullRatio)
                .upperSets(upperSets)
                .lowerSets(lowerSets)
                .upperLowerRatio(upperLowerRatio)
                .setsLast7Days(setsLast7Days)
                .balanceScore(balanceScore)
                .alerts(alerts)
                .deloadRecommended(deloadRecommended)
                .deloadShieldActive(shieldActive)
                .deloadShieldUntil(user.getDeloadShieldUntil())
                .deloadCooldownDays(cooldownDays)
                .build();
    }

    private WorkoutSuggestionDTO suggest(User user, Map<MuscleGroup, Integer> recovery,
                                         Map<MuscleGroup, LocalDateTime> lastTrained, LocalDateTime now,
                                         boolean deloadShieldActive, Integer todayWellnessReadiness) {
        Template best = null;
        int bestReadiness = 0;
        double bestScore = Double.NEGATIVE_INFINITY;
        for (Template t : TEMPLATES) {
            int readiness = readiness(t, recovery);
            double daysIdle = t.muscles().stream()
                    .map(m -> lastTrained.get(m) == null ? 7.0
                            : Math.min(7.0, Duration.between(lastTrained.get(m), now).toHours() / 24.0))
                    .mapToDouble(Double::doubleValue).average().orElse(7);
            double score = readiness + daysIdle;
            if (score > bestScore) {
                best = t;
                bestScore = score;
                bestReadiness = readiness;
            }
        }

        if (best == null || bestReadiness < 50) {
            return WorkoutSuggestionDTO.builder()
                    .type("REST")
                    .title("Descanso activo")
                    .reason("Todo tu cuerpo está por debajo del 50 %. Hoy toca recuperar: camina, estira y duerme bien.")
                    .readiness(bestReadiness)
                    .muscles(List.of())
                    .exercises(List.of())
                    .build();
        }

        boolean lowWellness = todayWellnessReadiness != null && todayWellnessReadiness < 50;
        int setReduction = deloadShieldActive ? 2 : (lowWellness ? 1 : 0);
        int effectiveReadiness = todayWellnessReadiness != null
                ? Math.min(bestReadiness, (bestReadiness + todayWellnessReadiness) / 2)
                : bestReadiness;

        List<String> names = best.muscles().stream().distinct().map(NAMES::get).collect(Collectors.toList());
        String title = deloadShieldActive
                ? best.title() + " (Semana de descarga)"
                : (lowWellness ? best.title() + " (Volumen moderado)" : best.title());
        String reason;
        if (deloadShieldActive) {
            reason = "Escudo de Descarga activo: baja volumen a 2 series y trabaja al 65 % de carga técnica en "
                    + joinSpanish(names) + ".";
        } else if (lowWellness) {
            reason = "Readiness de bienestar en " + todayWellnessReadiness + "/100: reducimos 1 serie para cuidar tu recuperación en "
                    + joinSpanish(names) + ".";
        } else if (todayWellnessReadiness != null && effectiveReadiness < bestReadiness) {
            reason = "Disponibilidad al " + effectiveReadiness + " % (músculos " + bestReadiness
                    + " %, bienestar " + todayWellnessReadiness + "/100): " + joinSpanish(names) + ".";
        } else {
            reason = (effectiveReadiness >= 85 ? "Listos al " + effectiveReadiness + " %: " : "Lo más recuperado (" + effectiveReadiness + " %): ")
                    + joinSpanish(names) + ".";
        }
        return WorkoutSuggestionDTO.builder()
                .type(best.type())
                .title(title)
                .reason(reason)
                .readiness(effectiveReadiness)
                .muscles(best.muscles().stream().distinct().map(Enum::name).collect(Collectors.toList()))
                .exercises(pickExercises(user, best, setReduction))
                .build();
    }

    private static int readiness(Template t, Map<MuscleGroup, Integer> recovery) {
        int total = 0, weight = 0;
        for (Slot s : t.slots()) {
            total += recovery.get(s.muscle()) * s.exercises();
            weight += s.exercises();
        }
        return weight == 0 ? 100 : Math.round((float) total / weight);
    }

    /** The user's most used exercises per muscle first, then compound lifts from the catalogue. */
    private List<SuggestedExerciseDTO> pickExercises(User user, Template template, int setReduction) {
        Long userId = user.getId();
        Map<Long, Long> usage = new HashMap<>();
        for (Object[] row : workoutSetRepository.countSetsByExercise(userId)) {
            usage.put((Long) row[0], (Long) row[1]);
        }
        String goal = user.getFitnessGoal() != null ? user.getFitnessGoal() : "GENERAL";
        int reps = switch (goal) {
            case "STRENGTH" -> 5;
            case "FAT_LOSS" -> 12;
            case "ENDURANCE" -> 15;
            default -> 10;
        };
        int rest = switch (goal) {
            case "STRENGTH" -> 150;
            case "FAT_LOSS" -> 60;
            case "ENDURANCE" -> 45;
            default -> 90;
        };

        Map<MuscleGroup, List<Exercise>> exercisesByMuscle = exerciseRepository
                .findByMuscleGroupIn(template.muscles()).stream()
                .filter(e -> !Boolean.TRUE.equals(e.getArchived()))
                .filter(e -> Boolean.TRUE.equals(e.getIsDefault())
                        || (e.getCreatedBy() != null && e.getCreatedBy().getId().equals(userId)))
                .collect(Collectors.groupingBy(Exercise::getMuscleGroup));

        Set<Long> used = new HashSet<>();
        List<SuggestedExerciseDTO> picked = new ArrayList<>();
        for (Slot slot : template.slots()) {
            List<Exercise> candidates = exercisesByMuscle.getOrDefault(slot.muscle(), List.of()).stream()
                    .filter(e -> !used.contains(e.getId()))
                    .sorted(Comparator.comparingLong((Exercise e) -> usage.getOrDefault(e.getId(), 0L)).reversed()
                            .thenComparing(e -> e.getCategory() == ExerciseCategory.COMPOUND ? 0 : 1)
                            .thenComparing(Exercise::getId))
                    .limit(slot.exercises())
                    .collect(Collectors.toList());
            for (Exercise e : candidates) {
                used.add(e.getId());
                boolean compound = e.getCategory() == ExerciseCategory.COMPOUND;
                int baseSets = compound && "STRENGTH".equals(goal) ? 4 : 3;
                int adjustedSets = Math.max(2, baseSets - setReduction);
                picked.add(SuggestedExerciseDTO.builder()
                        .exerciseId(e.getId())
                        .name(e.getName())
                        .muscleGroup(e.getMuscleGroup().name())
                        .category(e.getCategory().name())
                        .sets(adjustedSets)
                        .reps(reps)
                        .restSeconds(compound ? rest : Math.max(45, rest - 30))
                        .build());
            }
        }
        return picked;
    }

    private static String joinSpanish(List<String> items) {
        if (items.isEmpty()) return "";
        if (items.size() == 1) return items.get(0);
        return String.join(", ", items.subList(0, items.size() - 1)) + " y " + items.get(items.size() - 1);
    }
}
