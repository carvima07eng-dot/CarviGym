package com.carvigym.api.coach.service;

import com.carvigym.api.coach.dto.SpotterChatRequest;
import com.carvigym.api.coach.dto.SpotterChatResponse;

import java.text.Normalizer;
import java.util.List;
import java.util.Locale;
import java.util.Objects;
import java.util.regex.Pattern;

/**
 * Deterministic real-time Spanish biomechanical voice coach used whenever the external LLM
 * is not configured, slow, or unreachable. Uses word-boundary matching + Spanish negation/prevention
 * awareness so phrases like "no me duele" or "evitar dolor de hombro" never false-PAUSE.
 */
public final class SpotterLocalCoach {

    private static final String PAIN_NOUN = "(dolor|dolores|molestia|molestias|lesion|lesiones|pinchazo|pinchazos|calambre|tiron)";
    private static final String NEGATED_TAIL =
            "(\\s+(de|en)\\s+(la\\s+|el\\s+|los\\s+|las\\s+)?[a-z]+)?(\\s+ni\\s+(me\\s+)?(ningun\\s+|ninguna\\s+)?(duele|duelen|molesta|molestan|pincha|"
                    + PAIN_NOUN + "))?";

    private static final Pattern NEGATED_OR_PREVENTATIVE_PAIN_PATTERN = Pattern.compile(
            "(?<![a-z0-9])(" +
                    "no\\s+(me\\s+|te\\s+|le\\s+)?(duele|duelen|molesta|molestan|pincha)" + NEGATED_TAIL +
                    "|no\\s+(siento|tengo|hay|noto)\\s+(ningun\\s+|ninguna\\s+|nada\\s+de\\s+)?" + PAIN_NOUN + NEGATED_TAIL +
                    "|(sin|cero|nada\\s+de)\\s+(ningun\\s+|ninguna\\s+|nada\\s+de\\s+)?" + PAIN_NOUN + NEGATED_TAIL +
                    "|(evitar|prevenir|evito|prevengo|proteger|cuidar|reducir)\\s+(el\\s+|la\\s+|los\\s+|las\\s+|un\\s+|una\\s+)?" + PAIN_NOUN + NEGATED_TAIL +
                    "|indoloro|indolora" +
                    ")(?![a-z0-9])");

    private static final Pattern PAIN_PATTERN = wordBoundaryPattern(
            "dolor", "duele", "duelen", "pinchazo", "pincha", "lesion", "lesionado",
            "molestia", "molestias", "molesta", "mareo", "mareado", "calambre", "tiron", "crujido");

    private static final Pattern LOAD_PATTERN = wordBoundaryPattern(
            "bajo peso", "bajar peso", "bajo el peso", "bajo la carga", "bajar carga",
            "subo peso", "subir peso", "subo el peso", "subo la carga", "subir carga",
            "peso", "carga", "kilos", "kg", "subo", "velocidad", "rapido", "lento",
            "fatiga", "cansado", "rir", "fallo muscular");

    private static final Pattern REPS_PATTERN = wordBoundaryPattern(
            "cuantas", "llevo", "repeticion", "repeticiones", "reps", "cuenta");

    private static final Pattern DEPTH_PATTERN = wordBoundaryPattern(
            "profundidad", "profundo", "bajo", "bajando", "bajar", "rango",
            "paralelo", "angulo", "recorrido", "rom");

    private static final Pattern POSTURE_PATTERN = wordBoundaryPattern(
            "espalda", "respiracion", "respiro", "respirar", "core", "lumbar",
            "tronco", "pecho", "postura", "equilibrio");

    private static final Pattern FEEDBACK_PATTERN = wordBoundaryPattern(
            "fallo", "error", "mal", "corregir", "mejorar", "consejo",
            "como voy", "como lo hago", "tecnica", "bien", "clave", "claves");

    private static final Pattern REST_PATTERN = wordBoundaryPattern(
            "descanso", "descansar", "siguiente serie", "cuanto tiempo");

    private static final Pattern KNEE_PATTERN = wordBoundaryPattern("rodilla", "rodillas", "rotula");
    private static final Pattern BACK_PATTERN = wordBoundaryPattern("lumbar", "espalda", "columna", "ciatica");
    private static final Pattern SHOULDER_PATTERN = wordBoundaryPattern("hombro", "hombros", "manguito");
    private static final Pattern ELBOW_WRIST_PATTERN = wordBoundaryPattern("codo", "codos", "muneca", "munecas");
    private static final Pattern HIP_PATTERN = wordBoundaryPattern("cadera", "ingle", "gluteo");

    private SpotterLocalCoach() {}

    /**
     * Returns true ONLY when the athlete reports active pain/injury/dizziness, ignoring negated
     * ("no me duele", "sin dolor") or preventative ("evitar dolor", "prevenir lesión") clauses.
     */
    public static boolean hasPainSignal(String question) {
        String normalized = normalize(question);
        if (normalized.isEmpty()) return false;
        String stripped = NEGATED_OR_PREVENTATIVE_PAIN_PATTERN.matcher(normalized).replaceAll(" ");
        return PAIN_PATTERN.matcher(stripped).find();
    }

    public static SpotterChatResponse answer(SpotterChatRequest req) {
        String q = normalize(req.getQuestion());
        String ex = req.getExerciseName() != null && !req.getExerciseName().isBlank()
                ? req.getExerciseName().trim() : "el ejercicio";
        String profile = req.getProfile() != null ? req.getProfile().toLowerCase(Locale.ROOT).trim() : "squat";
        int reps = req.getReps() != null ? req.getReps() : 0;
        int score = req.getFormScore() != null ? req.getFormScore() : 90;
        double primaryAngle = req.getPrimaryAngle() != null ? req.getPrimaryAngle() : 160.0;
        double minAngle = req.getMinAngleReached() != null ? req.getMinAngleReached() : primaryAngle;
        double secondary = req.getSecondaryAngle() != null ? req.getSecondaryAngle() : 12.0;
        double avgVel = req.getAvgVelocity() != null ? req.getAvgVelocity() : 0.0;
        double velLoss = req.getVelocityLossPct() != null ? req.getVelocityLossPct() : 0.0;
        Double weight = req.getWeight();
        Integer rir = req.getEstimatedRir();
        List<String> issues = req.getRecentIssues() != null
                ? req.getRecentIssues().stream().filter(Objects::nonNull).filter(s -> !s.isBlank()).toList()
                : List.of();
        List<String> cues = req.getExerciseCues() != null
                ? req.getExerciseCues().stream().filter(Objects::nonNull).filter(s -> !s.isBlank()).toList()
                : List.of();

        // 1. Safety / pain detection ALWAYS first (negation-safe & joint-aware)
        if (hasPainSignal(req.getQuestion())) {
            return response(jointAwarePainAdvice(q), "PAUSE");
        }

        // 2. Load / weight / velocity BEFORE depth so "¿Bajo peso?" never misfires into depth
        if (LOAD_PATTERN.matcher(q).find()) {
            String weightPhrase = (weight != null && weight > 0) ? " con " + formatKg(weight) + " kilos" : "";
            if (reps < 2 || avgVel <= 0) {
                return response("Haz al menos dos repeticiones" + weightPhrase
                        + " para medir tu pérdida de velocidad y calcular si conviene subir, mantener o bajar el peso.", null);
            }
            if (velLoss >= 30 || (rir != null && rir <= 1)) {
                String dropSuggestion = (weight != null && weight >= 20)
                        ? "baja a unos " + formatKg(roundTo2Point5(weight * 0.925)) + " kilos"
                        : "baja un cinco o diez por ciento el peso";
                return response("Tu velocidad cayó un " + Math.round(velLoss) + " por ciento" + weightPhrase
                        + " y vas con RIR " + (rir != null ? rir : 1) + ". Si buscas calidad técnica, " + dropSuggestion + " para la próxima serie.", null);
            }
            if (velLoss < 15 && score >= 88) {
                String bumpSuggestion = (weight != null && weight > 0)
                        ? "puedes subir a " + formatKg(weight + 2.5) + " kilos"
                        : "puedes subir entre dos y medio y cinco kilos";
                return response("Vas muy sólido" + weightPhrase + " a " + String.format(Locale.US, "%.2f", avgVel)
                        + " metros por segundo y apenas pierdes velocidad. No hace falta bajar peso: " + bumpSuggestion + ".", null);
            }
            return response("Velocidad media de " + String.format(Locale.US, "%.2f", avgVel)
                    + " metros por segundo" + weightPhrase + " con " + Math.round(velLoss)
                    + " por ciento de pérdida. Mantén esta carga, está en tu zona óptima.", null);
        }

        // 3. Rep count / status
        if (REPS_PATTERN.matcher(q).find()) {
            if (reps == 0) {
                return response("Aún no hemos cerrado ninguna repetición completa en " + ex
                        + ". Colócate de perfil y arranca cuando estés listo.", null);
            }
            String rirText = rir != null ? " y te quedan unas " + rir + " en reserva." : ".";
            return response("Llevas " + reps + (reps == 1 ? " repetición" : " repeticiones")
                    + " con " + score + " sobre 100 de técnica" + rirText, null);
        }

        // 4. Depth / range of motion
        if (DEPTH_PATTERN.matcher(q).find()) {
            int roundedMin = (int) Math.round(minAngle);
            return switch (profile) {
                case "squat" -> {
                    if (reps == 0 && primaryAngle > 140) {
                        yield response("Todavía estás arriba en posición inicial. Haz una sentadilla y te digo tu ángulo exacto de rodilla.", null);
                    }
                    yield roundedMin <= 96
                            ? response("Tu profundidad es excelente: llegaste a " + roundedMin + " grados de rodilla, rompiendo el paralelo limpiamente.", null)
                            : response("Te quedaste en " + roundedMin + " grados de rodilla. Busca bajar unos " + Math.max(5, roundedMin - 92)
                                    + " grados más abriendo rodillas hacia las puntas.", null);
                }
                case "deadlift" -> roundedMin <= 105
                        ? response("Bisagra de cadera muy sólida a " + roundedMin + " grados. Mantén la barra pegada a las tibias y empuja el suelo.", null)
                        : response("Te quedaste algo alto en la bisagra con " + roundedMin + " grados de cadera. Lleva la cadera más atrás manteniendo espalda neutra.", null);
                case "pull" -> roundedMin <= 85
                        ? response("Recorrido completo de tracción a " + roundedMin + " grados de codo. Controla la bajada sin dejarte caer.", null)
                        : response("Te faltó cerrar un poco más la tracción: marcaste " + roundedMin + " grados de codo. Lleva los codos atrás juntando escápulas.", null);
                case "curl" -> roundedMin <= 65
                        ? response("Flexión completa a " + roundedMin + " grados. Mantén los codos pegados y controla el descenso.", null)
                        : response("Sube un poco más el antebrazo en la fase final, te quedaste en " + roundedMin + " grados.", null);
                case "press", "pushupdip" -> roundedMin <= 92
                        ? response("Rango completo a " + roundedMin + " grados de codo. Empuja explosivo manteniendo escápulas firmes.", null)
                        : response("Te faltó bajar un poco más: marcaste " + roundedMin + " grados de codo. Apunta a 90 grados controlados.", null);
                default -> response("Tu ángulo mínimo registrado es de " + roundedMin + " grados. Controla el punto más bajo sin rebotar.", null);
            };
        }

        // 5. Breathing / bracing / spine / posture
        if (POSTURE_PATTERN.matcher(q).find()) {
            int lean = (int) Math.round(secondary);
            return switch (profile) {
                case "squat" -> response("Tu inclinación de torso ronda los " + lean
                        + " grados. Toma aire hacia el abdomen antes de bajar, bloquea el core y sube liderando con el pecho.", null);
                case "deadlift" -> response("Activa los dorsales como si aplastaras una naranja en las axilas, respira profundo al abdomen y empuja el suelo con las piernas.", null);
                case "pushupdip" -> response("Aprieta glúteos y abdomen formando una tabla rígida de hombros a tobillos para que no caiga la cadera.", null);
                default -> response("Inhala y bloquea el abdomen antes de iniciar la bajada, y suelta el aire al superar el punto más difícil de la subida.", null);
            };
        }

        // 6. Mistakes / what to improve / technique cues
        if (FEEDBACK_PATTERN.matcher(q).find()) {
            if (!issues.isEmpty()) {
                String topIssue = issues.get(issues.size() - 1);
                return response("Tu técnica marca " + score + " sobre 100 en " + reps + " repeticiones. "
                        + "El ajuste principal ahora es: " + topIssue + ". En la siguiente rep concéntrate solo en eso.", null);
            }
            if (!cues.isEmpty()) {
                return response("En " + ex + " prioriza esta clave técnica: " + cues.get(0)
                        + (reps > 0 ? ". Llevas " + reps + " repeticiones con " + score + " sobre 100." : "."), null);
            }
            if (reps == 0) {
                return response("Estoy listo analizando " + ex + ". Colócate de perfil dejando ver todo el cuerpo y haz tu primera repetición para evaluarte.", null);
            }
            return response("Vas genial en " + ex + ": " + reps + " repeticiones con " + score
                    + " sobre 100 de técnica" + (avgVel > 0 ? " a " + String.format(Locale.US, "%.2f", avgVel) + " metros por segundo" : "")
                    + ". Mantén la bajada controlada y empuja firme.", null);
        }

        // 7. Rest / next set advice
        if (REST_PATTERN.matcher(q).find()) {
            return response(profile.equals("squat") || profile.equals("deadlift")
                    ? "Para un básico pesado como " + ex + ", descansa entre dos minutos y medio y tres minutos para recuperar potencia."
                    : "Descansa entre noventa segundos y dos minutos antes de la siguiente serie para mantener la calidad técnica.", null);
        }

        // Default contextual response referencing actual live telemetry & cues
        if (reps > 0) {
            String issueTail = !issues.isEmpty()
                    ? "Vigila especialmente: " + issues.get(issues.size() - 1) + "."
                    : (!cues.isEmpty() ? "Recuerda: " + cues.get(0) + "." : "La línea de movimiento se ve muy estable.");
            return response("En " + ex + " llevas " + reps + " repeticiones con " + score + " por ciento de técnica. "
                    + issueTail + " Pregúntame por profundidad, carga, espalda o velocidad cuando quieras.", null);
        }
        String cueHint = !cues.isEmpty() ? " Clave inicial: " + cues.get(0) + "." : "";
        return response("Te escucho perfectamente. Estamos en modo " + ex + "." + cueHint
                + " Haz unas repeticiones de perfil y pregúntame cómo vas de profundidad, espalda, velocidad o si debes subir peso.", null);
    }

    private static String jointAwarePainAdvice(String q) {
        if (KNEE_PATTERN.matcher(q).find()) {
            return "Para la serie ahora mismo por seguridad de tu rodilla. Descarga el peso, evita forzar la flexión y, si el pinchazo continúa, consúltalo con un fisioterapeuta.";
        }
        if (BACK_PATTERN.matcher(q).find()) {
            return "Para la serie de inmediato para proteger la zona lumbar. Suelta la carga con calma, camina suave sin redondear la espalda y consulta a un profesional si persiste.";
        }
        if (SHOULDER_PATTERN.matcher(q).find()) {
            return "Para la serie ahora mismo para proteger el hombro. Deja el peso en el soporte, evita empujes por encima de la cabeza y consulta a un fisioterapeuta si continúa.";
        }
        if (ELBOW_WRIST_PATTERN.matcher(q).find()) {
            return "Para la serie de inmediato para descargar codo y muñeca. Suelta la barra, revisa el agarre sin carga y consulta a un profesional si la molestia persiste.";
        }
        if (HIP_PATTERN.matcher(q).find()) {
            return "Para la serie ahora mismo para cuidar tu cadera. Retira la carga, evita rangos profundos con dolor y consúltalo con un fisioterapeuta si no cede.";
        }
        return "Si notas dolor agudo o pinchazo, para la serie ahora mismo y baja la carga. "
                + "Revisa tu postura sin peso y, si persiste, consúltalo con un fisioterapeuta.";
    }

    private static SpotterChatResponse response(String reply, String action) {
        return SpotterChatResponse.builder()
                .reply(reply)
                .source("BIOMECHANICS_ENGINE")
                .suggestedAction(action)
                .build();
    }

    private static double roundTo2Point5(double kg) {
        return Math.max(2.5, Math.round(kg / 2.5) * 2.5);
    }

    private static String formatKg(double kg) {
        return kg % 1 == 0 ? String.valueOf((int) kg) : String.format(Locale.US, "%.1f", kg);
    }

    private static Pattern wordBoundaryPattern(String... phrases) {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < phrases.length; i++) {
            if (i > 0) sb.append('|');
            sb.append("(?<![a-z0-9])").append(Pattern.quote(phrases[i])).append("(?![a-z0-9])");
        }
        return Pattern.compile(sb.toString());
    }

    static String normalize(String input) {
        if (input == null) return "";
        return Normalizer.normalize(input, Normalizer.Form.NFD)
                .replaceAll("\\p{M}", "")
                .toLowerCase(Locale.ROOT)
                .replaceAll("\\s+", " ")
                .trim();
    }
}
