package com.carvigym.api.config;

import com.carvigym.api.exercise.entity.Difficulty;
import com.carvigym.api.exercise.entity.Equipment;
import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.entity.ExerciseCategory;
import com.carvigym.api.exercise.entity.MovementPattern;
import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.exercise.repository.ExerciseRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.boot.CommandLineRunner;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.function.Function;
import java.util.stream.Collectors;

import static com.carvigym.api.exercise.entity.Difficulty.*;
import static com.carvigym.api.exercise.entity.Equipment.*;
import static com.carvigym.api.exercise.entity.ExerciseCategory.COMPOUND;
import static com.carvigym.api.exercise.entity.ExerciseCategory.ISOLATION;
import static com.carvigym.api.exercise.entity.MovementPattern.*;
import static com.carvigym.api.exercise.entity.MuscleGroup.*;

@Component
@RequiredArgsConstructor
@Slf4j
public class DataSeeder implements CommandLineRunner {

    private final ExerciseRepository exerciseRepository;

    private record ExerciseSpec(
            String name,
            MuscleGroup muscleGroup,
            ExerciseCategory category,
            String description,
            Equipment equipment,
            Difficulty difficulty,
            MovementPattern movementPattern,
            int defaultRestSeconds) {}

    @Override
    @Transactional
    public void run(String... args) {
        Map<String, Exercise> existingDefaults = exerciseRepository.findByIsDefaultTrue().stream()
                .collect(Collectors.toMap(
                        e -> e.getName().toLowerCase(Locale.ROOT),
                        Function.identity(),
                        (a, b) -> a));

        List<ExerciseSpec> specs = defaultCatalog();
        List<Exercise> toSave = new ArrayList<>();
        int inserted = 0;
        int updated = 0;

        for (ExerciseSpec spec : specs) {
            Exercise existing = existingDefaults.get(spec.name().toLowerCase(Locale.ROOT));
            if (existing == null) {
                toSave.add(Exercise.builder()
                        .name(spec.name())
                        .muscleGroup(spec.muscleGroup())
                        .category(spec.category())
                        .description(spec.description())
                        .equipment(spec.equipment())
                        .difficulty(spec.difficulty())
                        .movementPattern(spec.movementPattern())
                        .defaultRestSeconds(spec.defaultRestSeconds())
                        .archived(false)
                        .isDefault(true)
                        .build());
                inserted++;
            } else {
                boolean dirty = false;
                if (existing.getEquipment() != spec.equipment()) {
                    existing.setEquipment(spec.equipment());
                    dirty = true;
                }
                if (existing.getDifficulty() != spec.difficulty()) {
                    existing.setDifficulty(spec.difficulty());
                    dirty = true;
                }
                if (existing.getMovementPattern() != spec.movementPattern()) {
                    existing.setMovementPattern(spec.movementPattern());
                    dirty = true;
                }
                if (!Objects.equals(existing.getDefaultRestSeconds(), spec.defaultRestSeconds())) {
                    existing.setDefaultRestSeconds(spec.defaultRestSeconds());
                    dirty = true;
                }
                if (!Objects.equals(existing.getDescription(), spec.description())) {
                    existing.setDescription(spec.description());
                    dirty = true;
                }
                if (Boolean.TRUE.equals(existing.getArchived())) {
                    existing.setArchived(false);
                    dirty = true;
                }
                if (dirty) {
                    toSave.add(existing);
                    updated++;
                }
            }
        }

        if (!toSave.isEmpty()) {
            exerciseRepository.saveAll(toSave);
            log.info("Catálogo de ejercicios reconciliado: {} sembrados, {} actualizados.", inserted, updated);
        }
    }

    private static List<ExerciseSpec> defaultCatalog() {
        List<ExerciseSpec> list = new ArrayList<>(72);

        // CHEST
        list.add(spec("Press Banca", CHEST, COMPOUND, "Press de banca con barra en banco plano", BARBELL, INTERMEDIATE, PUSH_HORIZONTAL, 150));
        list.add(spec("Press Inclinado Mancuernas", CHEST, COMPOUND, "Press con mancuernas en banco inclinado", DUMBBELL, INTERMEDIATE, PUSH_HORIZONTAL, 120));
        list.add(spec("Press Banca Mancuernas", CHEST, COMPOUND, "Press de banca con mancuernas en banco plano", DUMBBELL, BEGINNER, PUSH_HORIZONTAL, 120));
        list.add(spec("Press Declinado", CHEST, COMPOUND, "Press de banca con barra en banco declinado", BARBELL, INTERMEDIATE, PUSH_HORIZONTAL, 120));
        list.add(spec("Aperturas con Mancuernas", CHEST, ISOLATION, "Aperturas en banco plano con mancuernas", DUMBBELL, BEGINNER, MovementPattern.ISOLATION, 75));
        list.add(spec("Fondos en Paralelas", CHEST, COMPOUND, "Fondos en barras paralelas enfocados en pecho", BODYWEIGHT, ADVANCED, PUSH_HORIZONTAL, 120));
        list.add(spec("Cruces en Polea", CHEST, ISOLATION, "Cruces de poleas para pecho", CABLE, BEGINNER, MovementPattern.ISOLATION, 60));
        list.add(spec("Press en Máquina", CHEST, COMPOUND, "Press de pecho en máquina", MACHINE, BEGINNER, PUSH_HORIZONTAL, 90));

        // BACK
        list.add(spec("Dominadas", BACK, COMPOUND, "Dominadas con agarre prono", BODYWEIGHT, ADVANCED, PULL_VERTICAL, 150));
        list.add(spec("Remo con Barra", BACK, COMPOUND, "Remo con barra inclinado", BARBELL, INTERMEDIATE, PULL_HORIZONTAL, 150));
        list.add(spec("Jalón al Pecho", BACK, COMPOUND, "Jalón al pecho en polea alta", CABLE, BEGINNER, PULL_VERTICAL, 90));
        list.add(spec("Remo con Mancuerna", BACK, COMPOUND, "Remo con mancuerna a una mano", DUMBBELL, BEGINNER, PULL_HORIZONTAL, 90));
        list.add(spec("Remo en Máquina", BACK, COMPOUND, "Remo sentado en máquina", MACHINE, BEGINNER, PULL_HORIZONTAL, 90));
        list.add(spec("Pullover", BACK, ISOLATION, "Pullover con mancuerna en banco plano", DUMBBELL, INTERMEDIATE, PULL_VERTICAL, 75));
        list.add(spec("Face Pull", BACK, ISOLATION, "Face pull en polea alta con cuerda", CABLE, BEGINNER, PULL_HORIZONTAL, 60));

        // SHOULDERS
        list.add(spec("Press Militar", SHOULDERS, COMPOUND, "Press militar con barra de pie", BARBELL, ADVANCED, PUSH_VERTICAL, 150));
        list.add(spec("Press Arnold", SHOULDERS, COMPOUND, "Press Arnold con mancuernas sentado", DUMBBELL, INTERMEDIATE, PUSH_VERTICAL, 105));
        list.add(spec("Elevaciones Laterales", SHOULDERS, ISOLATION, "Elevaciones laterales con mancuernas", DUMBBELL, BEGINNER, MovementPattern.ISOLATION, 60));
        list.add(spec("Elevaciones Frontales", SHOULDERS, ISOLATION, "Elevaciones frontales con mancuernas", DUMBBELL, BEGINNER, MovementPattern.ISOLATION, 60));
        list.add(spec("Pájaros", SHOULDERS, ISOLATION, "Elevaciones posteriores inclinado", DUMBBELL, INTERMEDIATE, MovementPattern.ISOLATION, 60));
        list.add(spec("Encogimientos de Hombros", SHOULDERS, ISOLATION, "Elevación escapular controlada con mancuernas para porción superior del hombro y trapecio", DUMBBELL, BEGINNER, MovementPattern.ISOLATION, 60));
        list.add(spec("Press Hombro Mancuernas", SHOULDERS, COMPOUND, "Press de hombro sentado con mancuernas", DUMBBELL, BEGINNER, PUSH_VERTICAL, 105));

        // BICEPS
        list.add(spec("Curl con Barra", BICEPS, ISOLATION, "Curl de bíceps con barra recta", BARBELL, BEGINNER, MovementPattern.ISOLATION, 75));
        list.add(spec("Curl Mancuernas", BICEPS, ISOLATION, "Curl de bíceps con mancuernas alterno", DUMBBELL, BEGINNER, MovementPattern.ISOLATION, 60));
        list.add(spec("Curl Martillo", BICEPS, ISOLATION, "Curl martillo con mancuernas", DUMBBELL, BEGINNER, MovementPattern.ISOLATION, 60));
        list.add(spec("Curl Concentrado", BICEPS, ISOLATION, "Curl concentrado sentado con mancuerna", DUMBBELL, BEGINNER, MovementPattern.ISOLATION, 60));
        list.add(spec("Curl en Polea", BICEPS, ISOLATION, "Curl de bíceps en polea baja", CABLE, BEGINNER, MovementPattern.ISOLATION, 60));
        list.add(spec("Curl Scott", BICEPS, ISOLATION, "Curl en banco Scott con barra EZ", BARBELL, INTERMEDIATE, MovementPattern.ISOLATION, 75));

        // TRICEPS
        list.add(spec("Extensiones en Polea", TRICEPS, ISOLATION, "Extensiones de tríceps en polea alta", CABLE, BEGINNER, MovementPattern.ISOLATION, 60));
        list.add(spec("Press Francés", TRICEPS, ISOLATION, "Press francés con barra EZ tumbado", BARBELL, INTERMEDIATE, MovementPattern.ISOLATION, 75));
        list.add(spec("Fondos en Banco", TRICEPS, COMPOUND, "Fondos de tríceps en banco", BODYWEIGHT, BEGINNER, PUSH_HORIZONTAL, 75));
        list.add(spec("Extensión Mancuerna sobre Cabeza", TRICEPS, ISOLATION, "Extensión de tríceps sobre cabeza con mancuerna", DUMBBELL, INTERMEDIATE, MovementPattern.ISOLATION, 60));
        list.add(spec("Patada de Tríceps", TRICEPS, ISOLATION, "Patada de tríceps con mancuerna", DUMBBELL, BEGINNER, MovementPattern.ISOLATION, 60));
        list.add(spec("Press Cerrado", TRICEPS, COMPOUND, "Press de banca con agarre cerrado", BARBELL, INTERMEDIATE, PUSH_HORIZONTAL, 120));

        // QUADRICEPS
        list.add(spec("Sentadilla", QUADRICEPS, COMPOUND, "Sentadilla trasera con barra", BARBELL, ADVANCED, SQUAT, 180));
        list.add(spec("Prensa de Piernas", QUADRICEPS, COMPOUND, "Prensa de piernas en máquina 45°", MACHINE, BEGINNER, SQUAT, 120));
        list.add(spec("Extensiones de Cuádriceps", QUADRICEPS, ISOLATION, "Extensiones de cuádriceps en máquina", MACHINE, BEGINNER, MovementPattern.ISOLATION, 60));
        list.add(spec("Sentadilla Búlgara", QUADRICEPS, COMPOUND, "Sentadilla búlgara con mancuernas", DUMBBELL, INTERMEDIATE, LUNGE, 105));
        list.add(spec("Sentadilla Hack", QUADRICEPS, COMPOUND, "Sentadilla hack en máquina", MACHINE, INTERMEDIATE, SQUAT, 120));
        list.add(spec("Zancadas", QUADRICEPS, COMPOUND, "Zancadas caminando con mancuernas", DUMBBELL, BEGINNER, LUNGE, 90));
        list.add(spec("Sentadilla Frontal", QUADRICEPS, COMPOUND, "Sentadilla frontal con barra", BARBELL, ADVANCED, SQUAT, 150));

        // HAMSTRINGS
        list.add(spec("Peso Muerto Rumano", HAMSTRINGS, COMPOUND, "Peso muerto rumano con barra", BARBELL, INTERMEDIATE, HINGE, 150));
        list.add(spec("Curl Femoral Tumbado", HAMSTRINGS, ISOLATION, "Curl femoral tumbado en máquina", MACHINE, BEGINNER, MovementPattern.ISOLATION, 75));
        list.add(spec("Curl Femoral Sentado", HAMSTRINGS, ISOLATION, "Curl femoral sentado en máquina", MACHINE, BEGINNER, MovementPattern.ISOLATION, 75));
        list.add(spec("Buenos Días", HAMSTRINGS, COMPOUND, "Buenos días con barra en espalda", BARBELL, ADVANCED, HINGE, 120));
        list.add(spec("Peso Muerto Convencional", HAMSTRINGS, COMPOUND, "Peso muerto convencional con barra", BARBELL, ADVANCED, HINGE, 180));

        // GLUTES
        list.add(spec("Hip Thrust", GLUTES, COMPOUND, "Hip thrust con barra en banco", BARBELL, INTERMEDIATE, HINGE, 120));
        list.add(spec("Puente de Glúteos", GLUTES, ISOLATION, "Puente de glúteos en suelo", BODYWEIGHT, BEGINNER, HINGE, 60));
        list.add(spec("Sentadilla Sumo", GLUTES, COMPOUND, "Sentadilla sumo con barra o mancuerna", BARBELL, INTERMEDIATE, SQUAT, 150));
        list.add(spec("Patada de Glúteo en Polea", GLUTES, ISOLATION, "Patada de glúteo en polea baja", CABLE, BEGINNER, MovementPattern.ISOLATION, 60));
        list.add(spec("Abducción de Cadera", GLUTES, ISOLATION, "Abducción de cadera en máquina", MACHINE, BEGINNER, MovementPattern.ISOLATION, 60));

        // CALVES
        list.add(spec("Elevación de Gemelos de Pie", CALVES, ISOLATION, "Elevación de gemelos de pie en máquina", MACHINE, BEGINNER, MovementPattern.ISOLATION, 60));
        list.add(spec("Elevación de Gemelos Sentado", CALVES, ISOLATION, "Elevación de gemelos sentado en máquina", MACHINE, BEGINNER, MovementPattern.ISOLATION, 60));
        list.add(spec("Elevación de Gemelos en Prensa", CALVES, ISOLATION, "Elevación de gemelos en prensa de piernas", MACHINE, BEGINNER, MovementPattern.ISOLATION, 60));

        // ABS
        list.add(spec("Crunch", ABS, ISOLATION, "Crunch abdominal en suelo", BODYWEIGHT, BEGINNER, MovementPattern.CORE, 45));
        list.add(spec("Plancha", ABS, ISOLATION, "Plancha frontal isométrica", BODYWEIGHT, BEGINNER, MovementPattern.CORE, 60));
        list.add(spec("Elevación de Piernas", ABS, ISOLATION, "Elevación de piernas colgado en barra con retroversión pélvica controlada", BODYWEIGHT, INTERMEDIATE, MovementPattern.CORE, 60));
        list.add(spec("Ab Wheel", ABS, ISOLATION, "Rodillo abdominal", OTHER, ADVANCED, MovementPattern.CORE, 75));
        list.add(spec("Crunch en Máquina", ABS, ISOLATION, "Crunch abdominal en máquina", MACHINE, BEGINNER, MovementPattern.CORE, 60));
        list.add(spec("Woodchop", ABS, COMPOUND, "Woodchop en polea", CABLE, INTERMEDIATE, MovementPattern.CORE, 60));

        // TRAPS
        list.add(spec("Encogimientos con Barra", TRAPS, ISOLATION, "Encogimientos de trapecios con barra", BARBELL, INTERMEDIATE, MovementPattern.ISOLATION, 75));
        list.add(spec("Encogimientos con Mancuernas", TRAPS, ISOLATION, "Encogimientos de trapecios con mancuernas", DUMBBELL, BEGINNER, MovementPattern.ISOLATION, 60));
        list.add(spec("Remo al Mentón", TRAPS, COMPOUND, "Remo al mentón con barra", BARBELL, INTERMEDIATE, PULL_VERTICAL, 90));

        // LATS
        list.add(spec("Jalón Agarre Cerrado", LATS, COMPOUND, "Jalón al pecho con agarre cerrado supino", CABLE, BEGINNER, PULL_VERTICAL, 90));
        list.add(spec("Pulldown con Cuerda", LATS, ISOLATION, "Pulldown con cuerda brazos rectos", CABLE, BEGINNER, PULL_VERTICAL, 60));

        // CORE
        list.add(spec("Plancha Lateral", MuscleGroup.CORE, ISOLATION, "Plancha lateral isométrica para oblicuos y estabilidad lumbar", BODYWEIGHT, BEGINNER, MovementPattern.CORE, 60));
        list.add(spec("Dead Bug", MuscleGroup.CORE, ISOLATION, "Control anti-extensión de core en decúbito supino", BODYWEIGHT, BEGINNER, MovementPattern.CORE, 45));
        list.add(spec("Pallof Press", MuscleGroup.CORE, ISOLATION, "Press anti-rotación en polea para estabilidad del core", CABLE, INTERMEDIATE, MovementPattern.CORE, 60));
        list.add(spec("Bird Dog", MuscleGroup.CORE, ISOLATION, "Estabilidad lumbo-pélvica alterna en cuadrupedia", BODYWEIGHT, BEGINNER, MovementPattern.CORE, 45));
        list.add(spec("Hollow Body Hold", MuscleGroup.CORE, ISOLATION, "Contracción isométrica de cadena anterior y core profundo", BODYWEIGHT, INTERMEDIATE, MovementPattern.CORE, 60));

        // FOREARMS
        list.add(spec("Curl de Muñeca", FOREARMS, ISOLATION, "Curl de muñeca con barra sentado", BARBELL, BEGINNER, MovementPattern.ISOLATION, 45));
        list.add(spec("Curl Inverso de Muñeca", FOREARMS, ISOLATION, "Curl inverso de muñeca con barra", BARBELL, BEGINNER, MovementPattern.ISOLATION, 45));
        list.add(spec("Farmer Walk", FOREARMS, COMPOUND, "Farmer walk con mancuernas pesadas", DUMBBELL, INTERMEDIATE, CARRY, 90));

        return list;
    }

    private static ExerciseSpec spec(String name, MuscleGroup muscleGroup, ExerciseCategory category,
                                     String description, Equipment equipment, Difficulty difficulty,
                                     MovementPattern movementPattern, int defaultRestSeconds) {
        return new ExerciseSpec(name, muscleGroup, category, description, equipment, difficulty, movementPattern, defaultRestSeconds);
    }
}
