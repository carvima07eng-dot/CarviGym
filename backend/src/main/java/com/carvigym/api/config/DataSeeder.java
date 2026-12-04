package com.carvigym.api.config;

import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.entity.ExerciseCategory;
import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.exercise.repository.ExerciseRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.boot.CommandLineRunner;
import org.springframework.stereotype.Component;

import java.util.ArrayList;
import java.util.List;

import static com.carvigym.api.exercise.entity.ExerciseCategory.COMPOUND;
import static com.carvigym.api.exercise.entity.ExerciseCategory.ISOLATION;
import static com.carvigym.api.exercise.entity.MuscleGroup.*;

@Component
@RequiredArgsConstructor
@Slf4j
public class DataSeeder implements CommandLineRunner {

    private final ExerciseRepository exerciseRepository;

    @Override
    public void run(String... args) {
        java.util.Set<String> existingNames = exerciseRepository.findByIsDefaultTrue().stream()
                .map(Exercise::getName)
                .collect(java.util.stream.Collectors.toSet());

        List<Exercise> exercises = new ArrayList<>();

        // CHEST
        exercises.add(exercise("Press Banca", CHEST, COMPOUND, "Press de banca con barra en banco plano"));
        exercises.add(exercise("Press Inclinado Mancuernas", CHEST, COMPOUND, "Press con mancuernas en banco inclinado"));
        exercises.add(exercise("Press Banca Mancuernas", CHEST, COMPOUND, "Press de banca con mancuernas en banco plano"));
        exercises.add(exercise("Press Declinado", CHEST, COMPOUND, "Press de banca con barra en banco declinado"));
        exercises.add(exercise("Aperturas con Mancuernas", CHEST, ISOLATION, "Aperturas en banco plano con mancuernas"));
        exercises.add(exercise("Fondos en Paralelas", CHEST, COMPOUND, "Fondos en barras paralelas enfocados en pecho"));
        exercises.add(exercise("Cruces en Polea", CHEST, ISOLATION, "Cruces de poleas para pecho"));
        exercises.add(exercise("Press en Máquina", CHEST, COMPOUND, "Press de pecho en máquina"));

        // BACK
        exercises.add(exercise("Dominadas", BACK, COMPOUND, "Dominadas con agarre prono"));
        exercises.add(exercise("Remo con Barra", BACK, COMPOUND, "Remo con barra inclinado"));
        exercises.add(exercise("Jalón al Pecho", BACK, COMPOUND, "Jalón al pecho en polea alta"));
        exercises.add(exercise("Remo con Mancuerna", BACK, COMPOUND, "Remo con mancuerna a una mano"));
        exercises.add(exercise("Remo en Máquina", BACK, COMPOUND, "Remo sentado en máquina"));
        exercises.add(exercise("Pullover", BACK, ISOLATION, "Pullover con mancuerna en banco plano"));
        exercises.add(exercise("Face Pull", BACK, ISOLATION, "Face pull en polea alta con cuerda"));

        // SHOULDERS
        exercises.add(exercise("Press Militar", SHOULDERS, COMPOUND, "Press militar con barra de pie"));
        exercises.add(exercise("Press Arnold", SHOULDERS, COMPOUND, "Press Arnold con mancuernas sentado"));
        exercises.add(exercise("Elevaciones Laterales", SHOULDERS, ISOLATION, "Elevaciones laterales con mancuernas"));
        exercises.add(exercise("Elevaciones Frontales", SHOULDERS, ISOLATION, "Elevaciones frontales con mancuernas"));
        exercises.add(exercise("Pájaros", SHOULDERS, ISOLATION, "Elevaciones posteriores inclinado"));
        exercises.add(exercise("Encogimientos de Hombros", SHOULDERS, ISOLATION, "Encogimientos con mancuernas"));
        exercises.add(exercise("Press Hombro Mancuernas", SHOULDERS, COMPOUND, "Press de hombro sentado con mancuernas"));

        // BICEPS
        exercises.add(exercise("Curl con Barra", BICEPS, ISOLATION, "Curl de bíceps con barra recta"));
        exercises.add(exercise("Curl Mancuernas", BICEPS, ISOLATION, "Curl de bíceps con mancuernas alterno"));
        exercises.add(exercise("Curl Martillo", BICEPS, ISOLATION, "Curl martillo con mancuernas"));
        exercises.add(exercise("Curl Concentrado", BICEPS, ISOLATION, "Curl concentrado sentado con mancuerna"));
        exercises.add(exercise("Curl en Polea", BICEPS, ISOLATION, "Curl de bíceps en polea baja"));
        exercises.add(exercise("Curl Scott", BICEPS, ISOLATION, "Curl en banco Scott con barra EZ"));

        // TRICEPS
        exercises.add(exercise("Extensiones en Polea", TRICEPS, ISOLATION, "Extensiones de tríceps en polea alta"));
        exercises.add(exercise("Press Francés", TRICEPS, ISOLATION, "Press francés con barra EZ tumbado"));
        exercises.add(exercise("Fondos en Banco", TRICEPS, COMPOUND, "Fondos de tríceps en banco"));
        exercises.add(exercise("Extensión Mancuerna sobre Cabeza", TRICEPS, ISOLATION, "Extensión de tríceps sobre cabeza con mancuerna"));
        exercises.add(exercise("Patada de Tríceps", TRICEPS, ISOLATION, "Patada de tríceps con mancuerna"));
        exercises.add(exercise("Press Cerrado", TRICEPS, COMPOUND, "Press de banca con agarre cerrado"));

        // QUADRICEPS
        exercises.add(exercise("Sentadilla", QUADRICEPS, COMPOUND, "Sentadilla trasera con barra"));
        exercises.add(exercise("Prensa de Piernas", QUADRICEPS, COMPOUND, "Prensa de piernas en máquina 45°"));
        exercises.add(exercise("Extensiones de Cuádriceps", QUADRICEPS, ISOLATION, "Extensiones de cuádriceps en máquina"));
        exercises.add(exercise("Sentadilla Búlgara", QUADRICEPS, COMPOUND, "Sentadilla búlgara con mancuernas"));
        exercises.add(exercise("Sentadilla Hack", QUADRICEPS, COMPOUND, "Sentadilla hack en máquina"));
        exercises.add(exercise("Zancadas", QUADRICEPS, COMPOUND, "Zancadas caminando con mancuernas"));
        exercises.add(exercise("Sentadilla Frontal", QUADRICEPS, COMPOUND, "Sentadilla frontal con barra"));

        // HAMSTRINGS
        exercises.add(exercise("Peso Muerto Rumano", HAMSTRINGS, COMPOUND, "Peso muerto rumano con barra"));
        exercises.add(exercise("Curl Femoral Tumbado", HAMSTRINGS, ISOLATION, "Curl femoral tumbado en máquina"));
        exercises.add(exercise("Curl Femoral Sentado", HAMSTRINGS, ISOLATION, "Curl femoral sentado en máquina"));
        exercises.add(exercise("Buenos Días", HAMSTRINGS, COMPOUND, "Buenos días con barra en espalda"));
        exercises.add(exercise("Peso Muerto Convencional", HAMSTRINGS, COMPOUND, "Peso muerto convencional con barra"));

        // GLUTES
        exercises.add(exercise("Hip Thrust", GLUTES, COMPOUND, "Hip thrust con barra en banco"));
        exercises.add(exercise("Puente de Glúteos", GLUTES, ISOLATION, "Puente de glúteos en suelo"));
        exercises.add(exercise("Sentadilla Sumo", GLUTES, COMPOUND, "Sentadilla sumo con barra o mancuerna"));
        exercises.add(exercise("Patada de Glúteo en Polea", GLUTES, ISOLATION, "Patada de glúteo en polea baja"));
        exercises.add(exercise("Abducción de Cadera", GLUTES, ISOLATION, "Abducción de cadera en máquina"));

        // CALVES
        exercises.add(exercise("Elevación de Gemelos de Pie", CALVES, ISOLATION, "Elevación de gemelos de pie en máquina"));
        exercises.add(exercise("Elevación de Gemelos Sentado", CALVES, ISOLATION, "Elevación de gemelos sentado en máquina"));
        exercises.add(exercise("Elevación de Gemelos en Prensa", CALVES, ISOLATION, "Elevación de gemelos en prensa de piernas"));

        // ABS
        exercises.add(exercise("Crunch", ABS, ISOLATION, "Crunch abdominal en suelo"));
        exercises.add(exercise("Plancha", ABS, ISOLATION, "Plancha frontal isométrica"));
        exercises.add(exercise("Elevación de Piernas", ABS, ISOLATION, "Elevación de piernas colgado"));
        exercises.add(exercise("Ab Wheel", ABS, ISOLATION, "Rodillo abdominal"));
        exercises.add(exercise("Crunch en Máquina", ABS, ISOLATION, "Crunch abdominal en máquina"));
        exercises.add(exercise("Woodchop", ABS, COMPOUND, "Woodchop en polea"));

        // TRAPS
        exercises.add(exercise("Encogimientos con Barra", TRAPS, ISOLATION, "Encogimientos de trapecios con barra"));
        exercises.add(exercise("Encogimientos con Mancuernas", TRAPS, ISOLATION, "Encogimientos de trapecios con mancuernas"));
        exercises.add(exercise("Remo al Mentón", TRAPS, COMPOUND, "Remo al mentón con barra"));

        // LATS
        exercises.add(exercise("Jalón Agarre Cerrado", LATS, COMPOUND, "Jalón al pecho con agarre cerrado supino"));
        exercises.add(exercise("Pulldown con Cuerda", LATS, ISOLATION, "Pulldown con cuerda brazos rectos"));

        // CORE
        exercises.add(exercise("Plancha Lateral", CORE, ISOLATION, "Plancha lateral isométrica para oblicuos y estabilidad lumbar"));
        exercises.add(exercise("Dead Bug", CORE, ISOLATION, "Control anti-extensión de core en decúbito supino"));
        exercises.add(exercise("Pallof Press", CORE, ISOLATION, "Press anti-rotación en polea para estabilidad del core"));
        exercises.add(exercise("Bird Dog", CORE, ISOLATION, "Estabilidad lumbo-pélvica alterna en cuadrupedia"));
        exercises.add(exercise("Hollow Body Hold", CORE, ISOLATION, "Contracción isométrica de cadena anterior y core profundo"));

        // FOREARMS
        exercises.add(exercise("Curl de Muñeca", FOREARMS, ISOLATION, "Curl de muñeca con barra sentado"));
        exercises.add(exercise("Curl Inverso de Muñeca", FOREARMS, ISOLATION, "Curl inverso de muñeca con barra"));
        exercises.add(exercise("Farmer Walk", FOREARMS, COMPOUND, "Farmer walk con mancuernas pesadas"));

        List<Exercise> missing = exercises.stream()
                .filter(e -> !existingNames.contains(e.getName()))
                .toList();
        if (!missing.isEmpty()) {
            exerciseRepository.saveAll(missing);
            log.info("Se sembraron {} ejercicios por defecto.", missing.size());
        }
    }

    private Exercise exercise(String name, MuscleGroup muscleGroup, ExerciseCategory category, String description) {
        return Exercise.builder()
                .name(name)
                .muscleGroup(muscleGroup)
                .category(category)
                .description(description)
                .isDefault(true)
                .build();
    }
}
