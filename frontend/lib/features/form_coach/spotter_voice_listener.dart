import 'dart:async';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:speech_to_text/speech_to_text.dart';
import 'pose_analyzer.dart';

enum SpotterCommandType {
  pause,
  resume,
  reset,
  muteCues,
  unmuteCues,
  finish,
  switchCamera,
  switchProfile,
  restStart,
  restStop,
  restAdd,
  question,
}

class SpotterVoiceIntent {
  final SpotterCommandType type;
  final FormProfile? targetProfile;
  final int? durationSeconds;
  final String rawText;

  const SpotterVoiceIntent({
    required this.type,
    required this.rawText,
    this.targetProfile,
    this.durationSeconds,
  });
}

/// Pure-Dart voice command parser: recognizes natural hands-free Spanish voice
/// controls (pause, resume, reset, mute, finish, switch camera/exercise, rest
/// timer controls) while guarding destructive commands against questions.
class SpotterCommandParser {
  static SpotterVoiceIntent parse(String raw) {
    final cleaned = raw.trim();
    final q = _normalize(cleaned);

    if (q.isEmpty) {
      return SpotterVoiceIntent(
        type: SpotterCommandType.question,
        rawText: cleaned,
      );
    }

    final isQuestion = _looksLikeQuestion(cleaned, q);

    // 1. Rest timer commands (matched BEFORE pause so "para el descanso" never pauses the scanner)
    if (!isQuestion) {
      if (_containsAny(q, [
        'para el descanso',
        'parar el descanso',
        'deten el descanso',
        'detener el descanso',
        'quita el descanso',
        'cancela el descanso',
        'cancelar el descanso',
        'salta el descanso',
        'saltar el descanso',
        'termina el descanso',
      ])) {
        return SpotterVoiceIntent(
          type: SpotterCommandType.restStop,
          rawText: cleaned,
        );
      }

      if (_containsAny(q, [
        'anade ',
        'anadir ',
        'suma ',
        'sumar ',
        'agrega ',
        'dame ',
        'pon ',
        'mas ',
      ]) &&
          (_containsAny(q, ['segundos mas', 'segundo mas', 'minuto mas', 'minutos mas']) ||
              _containsAny(q, ['anade ', 'anadir ', 'suma ', 'sumar ', 'agrega ']) &&
                  _containsAny(q, ['segundo', 'minuto', 'descanso']))) {
        final secs = _extractDurationSeconds(q) ?? 30;
        return SpotterVoiceIntent(
          type: SpotterCommandType.restAdd,
          durationSeconds: secs.clamp(5, 600),
          rawText: cleaned,
        );
      }

      if (_containsAny(q, [
            'pon descanso',
            'pon un descanso',
            'poner descanso',
            'inicia descanso',
            'inicia el descanso',
            'empieza descanso',
            'descanso de ',
            'temporizador de ',
            'cronometro de ',
            'cuenta atras de ',
          ]) ||
          (_containsAny(q, ['descanso', 'temporizador', 'cronometro']) &&
              _containsAny(q, ['pon ', 'poner ', 'inicia ', 'empieza ', 'activa ', 'dame ']) &&
              _extractDurationSeconds(q) != null)) {
        final secs = _extractDurationSeconds(q) ?? 90;
        return SpotterVoiceIntent(
          type: SpotterCommandType.restStart,
          durationSeconds: secs.clamp(10, 600),
          rawText: cleaned,
        );
      }
    }

    // 2. Explicit exercise / profile switching (guarded against questions)
    if (!isQuestion &&
        _containsAny(q, [
          'cambia a ',
          'cambiar a ',
          'cambia al ',
          'cambiar al ',
          'pon ',
          'ponme ',
          'modo ',
          'vamos con ',
        ])) {
      // Specific lower-body & isolation profiles BEFORE generic curl/press/squat!
      if (_containsAny(q, [
        'curl femoral',
        'curl de femoral',
        'leg curl',
        'femoral',
        'isquio',
      ])) {
        return SpotterVoiceIntent(
          type: SpotterCommandType.switchProfile,
          targetProfile: FormProfile.legCurl,
          rawText: cleaned,
        );
      }
      if (_containsAny(q, [
        'extensiones de cuadriceps',
        'extension de cuadriceps',
        'extension cuadriceps',
        'leg extension',
        'cuadriceps',
      ])) {
        return SpotterVoiceIntent(
          type: SpotterCommandType.switchProfile,
          targetProfile: FormProfile.legExtension,
          rawText: cleaned,
        );
      }
      if (_containsAny(q, [
        'hip thrust',
        'puente de gluteo',
        'puente gluteo',
        'puente de cadera',
        'glute bridge',
        'elevacion de cadera',
      ])) {
        return SpotterVoiceIntent(
          type: SpotterCommandType.switchProfile,
          targetProfile: FormProfile.hipThrust,
          rawText: cleaned,
        );
      }
      if (_containsAny(q, [
        'elevaciones laterales',
        'elevacion lateral',
        'lateral raise',
        'pajaros',
        'pajaro',
        'vuelos laterales',
        'vuelo lateral',
        'rear delt',
        'reverse fly',
      ])) {
        return SpotterVoiceIntent(
          type: SpotterCommandType.switchProfile,
          targetProfile: FormProfile.lateralRaise,
          rawText: cleaned,
        );
      }
      if (_containsAny(q, ['plancha', 'plank', 'hollow', 'core'])) {
        return SpotterVoiceIntent(
          type: SpotterCommandType.switchProfile,
          targetProfile: FormProfile.plankCore,
          rawText: cleaned,
        );
      }
      if (_containsAny(q, ['sentadilla', 'pierna', 'squat', 'prensa'])) {
        return SpotterVoiceIntent(
          type: SpotterCommandType.switchProfile,
          targetProfile: FormProfile.squat,
          rawText: cleaned,
        );
      }
      if (_containsAny(q, ['gluteo', 'puente'])) {
        return SpotterVoiceIntent(
          type: SpotterCommandType.switchProfile,
          targetProfile: FormProfile.hipThrust,
          rawText: cleaned,
        );
      }
      if (_containsAny(q, ['peso muerto', 'bisagra', 'rumano', 'deadlift'])) {
        return SpotterVoiceIntent(
          type: SpotterCommandType.switchProfile,
          targetProfile: FormProfile.deadlift,
          rawText: cleaned,
        );
      }
      if (_containsAny(q, ['press', 'banca', 'militar', 'pecho'])) {
        return SpotterVoiceIntent(
          type: SpotterCommandType.switchProfile,
          targetProfile: FormProfile.press,
          rawText: cleaned,
        );
      }
      if (_containsAny(q, ['curl', 'bicep', 'brazo'])) {
        return SpotterVoiceIntent(
          type: SpotterCommandType.switchProfile,
          targetProfile: FormProfile.curl,
          rawText: cleaned,
        );
      }
      if (_containsAny(q, ['flexion', 'fondo', 'pushup'])) {
        return SpotterVoiceIntent(
          type: SpotterCommandType.switchProfile,
          targetProfile: FormProfile.pushupDip,
          rawText: cleaned,
        );
      }
      if (_containsAny(q, ['dominada', 'remo', 'jalon', 'tiron', 'espalda'])) {
        return SpotterVoiceIntent(
          type: SpotterCommandType.switchProfile,
          targetProfile: FormProfile.pull,
          rawText: cleaned,
        );
      }
    }

    // 3. Camera switch (natural Spanish phrasing with or without articles)
    if (!isQuestion &&
        _containsAny(q, [
          'cambia camara',
          'cambiar camara',
          'cambia la camara',
          'cambiar la camara',
          'cambia de camara',
          'cambiar de camara',
          'camara trasera',
          'camara frontal',
          'gira la camara',
          'voltea la camara',
          'da la vuelta a la camara',
        ])) {
      return SpotterVoiceIntent(
        type: SpotterCommandType.switchCamera,
        rawText: cleaned,
      );
    }

    // 4. Pause / Resume / Reset / Mute / Unmute / Finish (destructive commands guarded against questions)
    if (!isQuestion) {
      if (q == 'pausa' ||
          q == 'pausar' ||
          q == 'para' ||
          _containsAny(q, [
            'pon pausa',
            'en pausa',
            'pausa la',
            'pausa el',
            'deten el',
            'para el escaner',
            'para la serie',
          ])) {
        return SpotterVoiceIntent(
          type: SpotterCommandType.pause,
          rawText: cleaned,
        );
      }
      if (q == 'sigue' ||
          q == 'reanuda' ||
          q == 'reanudar' ||
          q == 'continua' ||
          _containsAny(q, [
            'vuelve a contar',
            'sigue contando',
            'continua la serie',
            'reanuda el',
          ])) {
        return SpotterVoiceIntent(
          type: SpotterCommandType.resume,
          rawText: cleaned,
        );
      }
      if (q == 'reinicia' ||
          q == 'reiniciar' ||
          _containsAny(q, [
            'desde cero',
            'empezar de nuevo',
            'borra las reps',
            'pon a cero',
            'reinicia el',
            'reiniciar el',
            'reinicia la',
            'reiniciar la',
            'nueva serie',
            'reset',
          ])) {
        return SpotterVoiceIntent(
          type: SpotterCommandType.reset,
          rawText: cleaned,
        );
      }
      if (_containsAny(q, [
        'silencio',
        'callate',
        'sin voz',
        'quita la voz',
        'quita el sonido',
        'silencia',
      ])) {
        return SpotterVoiceIntent(
          type: SpotterCommandType.muteCues,
          rawText: cleaned,
        );
      }
      if (_containsAny(q, [
        'activa la voz',
        'activa el sonido',
        'pon la voz',
        'hablame',
        'enciende la voz',
        'con voz',
        'vuelve a hablar',
      ])) {
        return SpotterVoiceIntent(
          type: SpotterCommandType.unmuteCues,
          rawText: cleaned,
        );
      }
      if (_containsAny(q, [
        'terminar serie',
        'termina la serie',
        'terminar la serie',
        'guardar serie',
        'guarda la serie',
        'guardar la serie',
        'acabar serie',
        'acaba la serie',
        'acabar la serie',
        'aplicar serie',
        'aplica la serie',
      ])) {
        return SpotterVoiceIntent(
          type: SpotterCommandType.finish,
          rawText: cleaned,
        );
      }
    }

    return SpotterVoiceIntent(
      type: SpotterCommandType.question,
      rawText: cleaned,
    );
  }

  static bool _looksLikeQuestion(String raw, String q) {
    if (raw.contains('¿') || raw.contains('?')) return true;
    const interrogativeStarts = [
      'cuando ',
      'como ',
      'por que ',
      'porque ',
      'debo ',
      'deberia ',
      'tengo que ',
      'puedo ',
      'cuanto ',
      'cuanta ',
      'cuantas ',
      'cuantos ',
      'que ',
      'cual ',
      'es normal ',
      'conviene ',
    ];
    for (final s in interrogativeStarts) {
      if (q.startsWith(s)) return true;
    }
    return _containsAny(q, [
      ' cuando ',
      ' como ',
      ' por que ',
      ' debo ',
      ' deberia ',
      ' tengo que ',
      ' puedo ',
      ' conviene ',
      ' es mejor ',
      ' seria mejor ',
      ' o sigo',
      ' o paro',
      ' o continuo',
      ' crees que ',
      ' recomiendas ',
      ' que opinas',
    ]);
  }

  static int? _extractDurationSeconds(String q) {
    if (q.contains('minuto y medio') || q.contains('minuto medio')) {
      return 90;
    }
    if (q.contains('dos minutos y medio')) {
      return 150;
    }

    // Compound format: "1 minuto 30", "1 minuto y 30 segundos", "2 min 15"
    final compoundMatch = RegExp(
      r'(\d+)\s*(?:minuto|minutos|min)\s*(?:y\s*)?(\d+)\s*(?:segundo|segundos|seg)?',
    ).firstMatch(q);
    if (compoundMatch != null) {
      final mins = int.tryParse(compoundMatch.group(1) ?? '');
      final secs = int.tryParse(compoundMatch.group(2) ?? '');
      if (mins != null && secs != null) {
        return mins * 60 + secs;
      }
    }

    final digitMatch = RegExp(r'(\d+)\s*(minuto|minutos|min|segundo|segundos|seg)?')
        .firstMatch(q);
    if (digitMatch != null) {
      final value = int.tryParse(digitMatch.group(1) ?? '');
      if (value != null && value > 0) {
        final unit = digitMatch.group(2) ?? '';
        if (unit.startsWith('min')) return value * 60;
        if (unit.startsWith('seg')) return value;
        // Heuristic: small numbers like "descanso de 2" mean minutes if "minuto" appears elsewhere
        if (q.contains('minuto')) return value * 60;
        return value;
      }
    }

    // Spoken Spanish number words
    if (_containsAny(q, ['tres minutos', '3 minutos'])) return 180;
    if (_containsAny(q, ['dos minutos', '2 minutos'])) return 120;
    if (_containsAny(q, ['un minuto', '1 minuto'])) return 60;
    if (q.contains('ciento veinte')) return 120;
    if (q.contains('noventa')) return 90;
    if (q.contains('sesenta')) return 60;
    if (q.contains('cuarenta y cinco')) return 45;
    if (q.contains('treinta')) return 30;
    if (q.contains('veinte')) return 20;
    if (q.contains('quince')) return 15;
    return null;
  }

  static bool _containsAny(String text, List<String> needles) {
    for (final n in needles) {
      if (text.contains(n)) return true;
    }
    return false;
  }

  static bool _containsWord(String text, String word) {
    return ' $text '.contains(' $word ');
  }

  static bool _containsAnyWord(String text, List<String> words) {
    final padded = ' $text ';
    for (final w in words) {
      if (padded.contains(' $w ')) return true;
    }
    return false;
  }

  static String _normalize(String s) {
    return s
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ü', 'u')
        .replaceAll('ñ', 'n')
        .replaceAll(RegExp(r'[^a-z0-9\s]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}

/// Instant on-device Spanish biomechanical conversational engine used for
/// 0 ms local safety/status answers and as an immediate offline fallback when
/// the backend LLM is unreachable.
class OfflineSpotterBrain {
  static final List<RegExp> _negatedPainSpanPatterns = [
    // "indoloro" / "indolora" contains substring "dolor"
    RegExp(r'\bindolor[oa]s?\b'),
    // "(ya) no / nunca / tampoco / ni (me/te/le/se) (esta) duele / doliendo / molesta"
    RegExp(
      r'\b(?:(?:ya\s+)?no|nunca|tampoco|ni)\s+(?:(?:me|te|le|se)\s+)?(?:esta\s+)?(?:duele|doliendo|molesta)\b',
    ),
    // "no tengo/siento/noto/hay (nada de / ningun(a)) dolor/molestia/lesion/pinchazo/mareo/calambre"
    RegExp(
      r'\bno\s+(?:tengo|siento|noto|hay)\s+(?:(?:nada\s+de|ningun[oa]?|un[oa]?)\s+)?(?:dolor\w*|molestia\w*|lesion\w*|pinchazo\w*|mareo\w*|calambre\w*)(?:\s+(?:ni|y)\s+(?:dolor\w*|molestia\w*|lesion\w*|pinchazo\w*|mareo\w*|calambre\w*))*\b',
    ),
    // "sin / cero / nada de / ningun(a) dolor/molestia/lesion/pinchazo/mareo/calambre (ni ...)"
    RegExp(
      r'\b(?:sin|cero|nada\s+de|ningun[oa]?)\s+(?:dolor\w*|molestia\w*|lesion\w*|pinchazo\w*|mareo\w*|calambre\w*)(?:\s+ni\s+(?:dolor\w*|molestia\w*|lesion\w*|pinchazo\w*|mareo\w*|calambre\w*))*\b',
    ),
    // "evitar / prevenir / prevencion de / para no tener (el/la/los/las/un/una/cualquier) dolor/molestia/lesion/pinchazo/tiron"
    RegExp(
      r'\b(?:evitar|prevenir|prevencion\s+de|para\s+no\s+tener)\s+(?:(?:el|la|los|las|un|una|cualquier)\s+)?(?:dolor\w*|molestia\w*|lesion\w*|pinchazo\w*|tiron\w*)(?:\s+(?:ni|y|o)\s+(?:dolor\w*|molestia\w*|lesion\w*|pinchazo\w*|tiron\w*))*\b',
    ),
    // "(para) no lesionar(me/te/se)"
    RegExp(r'\b(?:para\s+no|no)\s+lesionar(?:me|te|se)?\b'),
  ];

  /// Returns true when the athlete reports pain, pinching, dizziness, or injury.
  /// Always handled in 0 ms locally so the scanner auto-pauses immediately.
  /// Strips negated & preventative Spanish spans (e.g. "ya no me duele",
  /// "sin dolor ni molestias", "evitar un dolor", "prevenir lesión", "indoloro")
  /// before testing residual text so compound statements like "quiero que sea
  /// indoloro porque me duele el hombro" or "no me duele la rodilla solo siento
  /// un pinchazo en el hombro" STILL trigger safety PAUSE!
  static bool isPainQuery(String question) {
    final normalizedRaw = question
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ü', 'u')
        .replaceAll('ñ', 'n');

    final rawClauses = normalizedRaw.split(
      RegExp(r'[,;.]|\bpero\b|\baunque\b|\bsin embargo\b'),
    );

    const painTriggers = [
      'dolor',
      'duele',
      'doliendo',
      'pinchazo',
      'lesion',
      'molestia',
      'molesta',
      'mareo',
      'calambre',
      'un tiron',
      'tiron muscular',
      'tiron en ',
      'dio tiron',
      'note tiron',
      'siento tiron',
      'tengo tiron',
    ];

    for (final rawClause in rawClauses) {
      var residual = SpotterCommandParser._normalize(rawClause);
      if (residual.isEmpty) continue;
      for (final pattern in _negatedPainSpanPatterns) {
        residual = residual.replaceAll(pattern, ' ');
      }
      residual = residual.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (residual.isEmpty) continue;
      if (SpotterCommandParser._containsAny(residual, painTriggers)) {
        return true;
      }
    }
    return false;
  }

  /// Returns true for live real-time status queries that can be answered
  /// accurately in 0 ms locally from live camera & rest-timer telemetry.
  static bool isLiveStatusQuery(String question) {
    final q = SpotterCommandParser._normalize(question);
    if (isPainQuery(question)) return false;
    return SpotterCommandParser._containsAny(q, [
      'cuantas reps',
      'cuantas llevo',
      'cuantas repeticiones',
      'que puntuacion',
      'puntuacion llevo',
      'que nota llevo',
      'cuanto descanso',
      'descanso queda',
      'queda de descanso',
      'tiempo de descanso queda',
    ]);
  }

  static ({String reply, String? suggestedAction}) answer({
    required String question,
    required String exerciseName,
    required FormProfile profile,
    required FormAnalysisSnapshot? snapshot,
    double? weight,
    List<String> exerciseCues = const [],
    int? restRemainingSeconds,
  }) {
    final q = SpotterCommandParser._normalize(question);
    final reps = snapshot?.reps ?? 0;
    final score = snapshot?.formScore ?? 92;
    // Prefer the most recent rep's minimum angle so feedback reflects CURRENT form
    final activeMinAngle = (snapshot?.lastRepMinAngle ??
            snapshot?.minAngleReached ??
            snapshot?.primaryAngle ??
            165)
        .round();
    final secondary = (snapshot?.secondaryAngle ?? 12).round();
    final avgVel = snapshot?.avgVelocity ?? 0.0;
    final velLoss = snapshot?.velocityLossPct ?? 0.0;
    final rir = snapshot?.estimatedRir;
    final issues = snapshot?.recentIssues ?? const <String>[];

    // 1. Joint-aware safety / pain guidance FIRST (0 ms local + PAUSE)
    if (isPainQuery(question)) {
      if (SpotterCommandParser._containsAny(
          q, ['rodilla', 'rotula', 'menisco', 'tendon rotuliano'])) {
        return (
          reply:
              'Detén la serie ahora mismo por esa molestia en la rodilla. Descarga el peso, evita forzar la flexión profunda y comprueba que la rodilla siga la línea del pie sin colapsar hacia dentro. Si el pinchazo persiste, consúltalo con un fisio.',
          suggestedAction: 'PAUSE',
        );
      }
      if (SpotterCommandParser._containsAny(
          q, ['lumbar', 'espalda baja', 'espalda', 'cintura', 'columna'])) {
        return (
          reply:
              'Detén la serie ahora mismo para proteger tu zona lumbar. Suelta la carga, evita redondear la espalda y revisa la respiración abdominal y el bloqueo de core sin peso. Si el dolor persiste o irradia, consulta con un fisioterapeuta.',
          suggestedAction: 'PAUSE',
        );
      }
      if (SpotterCommandParser._containsAny(
          q, ['hombro', 'manguito', 'deltoides', 'clavicula'])) {
        return (
          reply:
              'Detén la serie ahora mismo por esa molestia en el hombro. Baja la carga, revisa la retracción escapular y evita abrir en exceso los codos o forzar el final del recorrido. Si sigue el pinchazo, revísalo con un especialista.',
          suggestedAction: 'PAUSE',
        );
      }
      if (SpotterCommandParser._containsAny(
          q, ['codo', 'antebrazo', 'muneca', 'bicep'])) {
        return (
          reply:
              'Detén la serie ahora mismo por esa molestia en el codo o la muñeca. Reduce la carga, revisa que la muñeca esté neutra sin hiperextender y descansa la articulación. Consúltalo con un fisio si continúa.',
          suggestedAction: 'PAUSE',
        );
      }
      return (
        reply:
            'Si notas dolor agudo o pinchazo, detén la serie ahora mismo y baja el peso. Revisa la postura sin carga y consulta con un fisio si persiste.',
        suggestedAction: 'PAUSE',
      );
    }

    // 2. Live rest timer status / rest duration advice
    if (SpotterCommandParser._containsAny(q, [
      'cuanto descanso',
      'descanso queda',
      'queda de descanso',
      'tiempo de descanso',
      'descanso',
      'descansar',
    ])) {
      if (restRemainingSeconds != null && restRemainingSeconds > 0) {
        final mins = restRemainingSeconds ~/ 60;
        final secs = restRemainingSeconds % 60;
        final formatted = mins > 0
            ? (secs > 0 ? '$mins minutos y $secs segundos' : '$mins ${mins == 1 ? 'minuto' : 'minutos'}')
            : '$secs segundos';
        return (
          reply:
              'Te quedan $formatted de descanso. Aprovecha para soltar tensión y preparar la siguiente serie.',
          suggestedAction: null,
        );
      }
      final recommended = (profile == FormProfile.squat || profile == FormProfile.deadlift)
          ? 'entre dos minutos y medio y tres minutos'
          : 'entre noventa segundos y dos minutos';
      return (
        reply:
            'No tienes ningún temporizador de descanso activo ahora mismo. Para $exerciseName te recomiendo descansar $recommended, o dime "pon descanso de 90 segundos".',
        suggestedAction: null,
      );
    }

    // 3. Muscle / anatomy questions (BEFORE depth/load/technique so "trabajo" never shadows)
    if (SpotterCommandParser._containsAny(q, [
      'que musculo',
      'musculos trabaj',
      'que trabaj',
      'que parte trabaj',
      'para que sirve',
      'musculatura',
    ])) {
      return (
        reply: _muscleGuidanceFor(profile, exerciseName),
        suggestedAction: null,
      );
    }

    // 4. Live rep count & score queries
    if (SpotterCommandParser._containsAny(q, [
      'cuantas',
      'llevo',
      'reps',
      'repeticion',
      'puntuacion',
      'nota llevo',
      'cuenta',
    ])) {
      if (reps == 0) {
        return (
          reply:
              'Todavía no hemos cerrado ninguna repetición completa en $exerciseName. Colócate de perfil y arranca.',
          suggestedAction: null,
        );
      }
      final rirNote = rir != null ? ' y te quedan unas $rir en reserva.' : '.';
      return (
        reply:
            'Llevas $reps ${reps == 1 ? 'repetición' : 'repeticiones'} con $score sobre 100 de técnica$rirNote',
        suggestedAction: null,
      );
    }

    // 5. "When should I stop / finish the set?" questions
    if (SpotterCommandParser._containsAny(q, [
      'cuando debo terminar',
      'cuando terminar',
      'cuando parar',
      'cuando acabar',
      'sigo o paro',
      'hago mas',
    ])) {
      if (reps == 0) {
        return (
          reply:
              'Acabas de empezar la serie. Haz tus repeticiones con control y te avisaré en cuanto caiga tu velocidad cerca del fallo.',
          suggestedAction: null,
        );
      }
      if (velLoss >= 28 || (rir != null && rir <= 1) || score < 78) {
        return (
          reply:
              'Llevas $reps reps con ${velLoss.round()}% de pérdida de velocidad${rir != null ? ' y RIR ~$rir' : ''}. Cierra ya o haz como máximo una más con técnica limpia.',
          suggestedAction: null,
        );
      }
      return (
        reply:
            'Todavía mantienes buena velocidad (${avgVel.toStringAsFixed(2)} m/s) y técnica al $score%. Puedes seguir hasta notar fatiga o quedarte en RIR 1 o 2.',
        suggestedAction: null,
      );
    }

    // 6. Load / weight / velocity / fatigue intent BEFORE depth so "¿Bajo el peso?" never hits depth!
    final asksLowerWeight = SpotterCommandParser._containsAny(q, [
      'bajo el peso',
      'bajar el peso',
      'bajo peso',
      'bajar peso',
      'quito peso',
      'quitar peso',
      'menos peso',
      'bajo carga',
      'bajar carga',
      'demasiado peso',
      'muy pesado',
    ]);
    final isLoadQuestion = asksLowerWeight ||
        SpotterCommandParser._containsAnyWord(
            q, ['peso', 'carga', 'kilos', 'kilo', 'kg', 'subo', 'rir']) ||
        SpotterCommandParser._containsAny(
            q, ['subir peso', 'mas peso', 'velocidad', 'fatiga', 'cansado']);

    if (isLoadQuestion) {
      final weightStr = (weight != null && weight > 0)
          ? '${weight == weight.roundToDouble() ? weight.toStringAsFixed(0) : weight.toStringAsFixed(1)} kg'
          : null;

      if (asksLowerWeight) {
        if (score < 82 || velLoss >= 28 || (rir != null && rir <= 1)) {
          final lowerTarget = (weight != null && weight >= 10)
              ? ' a unos ${(weight * 0.9 / 2.5).round() * 2.5} kg'
              : ' entre un 5 y un 10 por ciento';
          return (
            reply:
                'Sí, conviene bajar el peso$lowerTarget para recuperar control técnico (ahora vas al $score% con ${velLoss.round()}% de pérdida de velocidad). Prioriza calidad de movimiento.',
            suggestedAction: null,
          );
        }
        return (
          reply:
              'No hace falta bajar el peso${weightStr != null ? ' ($weightStr)' : ''}: tu técnica marca $score sobre 100${avgVel > 0 ? ' a ${avgVel.toStringAsFixed(2)} m/s' : ''}. Mantén esta carga con confianza.',
          suggestedAction: null,
        );
      }

      if (reps < 2 || avgVel <= 0) {
        return (
          reply:
              'Completa al menos dos repeticiones${weightStr != null ? ' con $weightStr' : ''} para medir tu velocidad de subida y saber si conviene subir o bajar kilos.',
          suggestedAction: null,
        );
      }
      if (velLoss >= 30 || (rir != null && rir <= 1)) {
        return (
          reply:
              'Tu velocidad cayó un ${velLoss.round()} por ciento, estás cerca del fallo con RIR ${rir ?? 1}. Mantén ${weightStr ?? 'el peso'} y cierra limpio.',
          suggestedAction: null,
        );
      }
      if (velLoss < 15 && score >= 88) {
        final nextWeight = (weight != null && weight > 0)
            ? ' hasta ${(weight + 2.5).toStringAsFixed(1)} o ${(weight + 5).toStringAsFixed(0)} kg'
            : ' entre dos y medio y cinco kilos';
        return (
          reply:
              'Vas sobrado a ${avgVel.toStringAsFixed(2)} metros por segundo con técnica impecable. En la siguiente serie puedes subir$nextWeight.',
          suggestedAction: null,
        );
      }
      return (
        reply:
            'Velocidad media de ${avgVel.toStringAsFixed(2)} metros por segundo con ${velLoss.round()} por ciento de pérdida. Carga${weightStr != null ? ' ($weightStr)' : ''} ideal para progresar.',
        suggestedAction: null,
      );
    }

    // 7. Depth / range of motion (safely after load so "bajo el peso" never lands here)
    if (SpotterCommandParser._containsAny(q, [
          'profund',
          'bajando',
          'paralelo',
          'angulo',
          'recorrido',
          'rango',
          'bajar mas',
          'baje suficiente',
        ]) ||
        SpotterCommandParser._containsWord(q, 'bajo')) {
      if (reps == 0 && activeMinAngle > 140) {
        return (
          reply:
              'Aún estás arriba. Haz una repetición y te digo tu ángulo exacto en grados.',
          suggestedAction: null,
        );
      }
      if (profile == FormProfile.squat) {
        return (
          reply: activeMinAngle <= 96
              ? 'Profundidad excelente: llegaste a $activeMinAngle grados de rodilla, rompiendo paralelo con control.'
              : 'Te quedaste en $activeMinAngle grados de rodilla. Baja unos ${(activeMinAngle - 92).clamp(5, 30)} grados más abriendo rodillas.',
          suggestedAction: null,
        );
      }
      return (
        reply:
            'Tu ángulo mínimo reciente ha sido de $activeMinAngle grados en ${profile.shortLabel}. Busca mantener ese rango sin rebotar.',
        suggestedAction: null,
      );
    }

    // 8. Posture / breathing / core / spine (incorporating exerciseCues if provided)
    if (SpotterCommandParser._containsAny(
        q, ['espalda', 'pecho', 'respir', 'core', 'postura', 'lumbar', 'codos'])) {
      final cueAddon = exerciseCues.isNotEmpty
          ? ' Clave para $exerciseName: ${exerciseCues.first}.'
          : '';
      return (
        reply: (profile == FormProfile.squat
                ? 'Tu torso se inclina unos $secondary grados. Toma aire profundo al abdomen antes de bajar, aprieta el core y sube con el pecho arriba.'
                : 'Bloquea abdomen antes de iniciar cada rep, mantén escápulas firmes y suelta el aire al superar la parte dura.') +
            cueAddon,
        suggestedAction: null,
      );
    }

    // 9. "Is it normal...?" reassurance (preventing 'normal' from matching 'mal'!)
    if (SpotterCommandParser._containsAny(q, ['es normal', 'normal que'])) {
      return (
        reply:
            'Es normal notar fatiga muscular progresiva y algo de caída de velocidad conforme avanzas en la serie, siempre que no haya dolor agudo ni pérdida de postura. Ahora marcas $score% de técnica.',
        suggestedAction: null,
      );
    }

    // 10. Mistakes / coaching evaluation (word-boundary check for 'mal'!)
    if (SpotterCommandParser._containsAny(
          q,
          ['fallo', 'error', 'como voy', 'como lo hago', 'consejo', 'tecnica', 'mejorar'],
        ) ||
        SpotterCommandParser._containsWord(q, 'mal')) {
      if (issues.isNotEmpty) {
        return (
          reply:
              'Llevas $score sobre 100 en $reps repeticiones. El foco principal ahora es: ${issues.last}.',
          suggestedAction: null,
        );
      }
      if (reps == 0) {
        final cueAddon = exerciseCues.isNotEmpty ? ' Recuerda: ${exerciseCues.first}.' : '';
        return (
          reply:
              'Te veo listo para $exerciseName. Empieza la serie de perfil y te iré analizando cada repetición.$cueAddon',
          suggestedAction: null,
        );
      }
      return (
        reply:
            'Vas muy bien: $reps repeticiones con $score por ciento de técnica en $exerciseName. Mantén el ritmo controlado.',
        suggestedAction: null,
      );
    }

    return (
      reply: reps > 0
          ? 'Te escucho. En $exerciseName llevas $reps reps con $score por ciento de técnica. Pregúntame por profundidad, espalda, velocidad o si subir peso.'
          : 'Te escucho perfectamente. Estamos en $exerciseName: haz una repetición o pregúntame sobre técnica, peso o postura.',
      suggestedAction: null,
    );
  }

  static String _muscleGuidanceFor(FormProfile profile, String exerciseName) {
    final lower = exerciseName.toLowerCase();
    if (lower.contains('femoral') || lower.contains('leg curl')) {
      return 'En $exerciseName trabajas principalmente los isquiotibiales (femoral) y secundariamente los gemelos al flexionar la rodilla.';
    }
    if (lower.contains('cuadriceps') || lower.contains('cuádriceps') || lower.contains('leg extension')) {
      return 'En $exerciseName aíslas directamente las cuatro cabezas del cuádriceps al extender la rodilla.';
    }
    return switch (profile) {
      FormProfile.squat =>
        'En $exerciseName trabajas principalmente cuádriceps y glúteo mayor, con fuerte estabilización de aductores, core y erectores espinales.',
      FormProfile.deadlift =>
        'En $exerciseName trabajas toda la cadena posterior: isquiotibiales, glúteos, erectores lumbares, dorsales, trapecio y agarre.',
      FormProfile.press =>
        lower.contains('militar') || lower.contains('hombro') || lower.contains('shoulder')
            ? 'En $exerciseName trabajas deltoides anterior y medio, tríceps y estabilizadores del core y escápulas.'
            : 'En $exerciseName trabajas principalmente pectoral mayor, deltoides anterior y tríceps, con estabilización escapular.',
      FormProfile.curl =>
        'En $exerciseName trabajas bíceps braquial, braquial anterior y braquiorradial del antebrazo.',
      FormProfile.pushupDip =>
        'En $exerciseName trabajas pectoral, tríceps y deltoides anterior, además de gran activación de abdomen y serrato.',
      FormProfile.pull =>
        'En $exerciseName trabajas dorsal ancho, romboides, trapecio medio e inferior, deltoides posterior y bíceps.',
      FormProfile.legExtension =>
        'En $exerciseName aíslas directamente las cuatro cabezas del cuádriceps al extender la rodilla con control.',
      FormProfile.legCurl =>
        'En $exerciseName trabajas principalmente los isquiotibiales (femoral) y secundariamente los gemelos al flexionar la rodilla.',
      FormProfile.hipThrust =>
        'En $exerciseName trabajas principalmente el glúteo mayor en máxima contracción arriba, con apoyo de isquiotibiales y core.',
      FormProfile.lateralRaise =>
        'En $exerciseName trabajas el deltoides medio (y deltoides posterior en pájaros), estabilizando escápulas y trapecio.',
      FormProfile.plankCore =>
        'En $exerciseName trabajas recto abdominal, transverso, oblicuos, glúteos y serrato para estabilizar la columna.',
    };
  }
}

/// Cross-platform Speech-to-Text controller wrapping `speech_to_text`.
///
/// Native crash & UX protections:
/// - **Desktop short-circuit**: immediately returns `false` on Windows/Linux so
///   `speech_to_text_windows` never triggers its `std::terminate()` destructor
///   deadlock or off-thread crash.
/// - **Android 13–16 crash fix**: NEVER calls `_stt.locales()` on Android (which
///   triggers an off-main-thread `recognizer.destroy()` `RuntimeException` in
///   `speech_to_text 7.5.0`); sets BCP-47 `'es-ES'` directly.
/// - **Verifies `_stt.isListening`** after `listen()` so UI never freezes in `"Oigo…"`.
/// - **Two-stage timeout**: opens with `pauseFor: 7s` for 2 m gym distance, then
///   dynamically shortens to `1.8s` via `changePauseFor()` on first partial word.
/// - **1000 ms done-fallback timer** so cloud final transcripts aren't clipped.
/// - **Smart recovery**: inline hint on `error_no_match`/`error_speech_timeout`,
///   single automatic retry on `error_busy`, and automatic `onDevice: true`
///   fallback on `error_network`.
class SpotterVoiceListener {
  static const String _defaultLocale = 'es-ES';

  final SpeechToText _stt;
  bool _available = false;
  bool _listening = false;
  bool _localeResolved = false;
  String _localeId = _defaultLocale;

  int _sessionId = 0;
  bool _emittedFinal = false;
  bool _shortenedPauseFor = false;
  bool _retriedBusy = false;
  bool _retriedOnDevice = false;
  bool _useOnDeviceFallback = false;
  bool _currentAttemptOnDevice = false;
  Completer<bool>? _pendingRetryCompleter;
  Duration _activeInitialPause = const Duration(seconds: 7);
  String _latestRecognized = '';
  Timer? _doneFallbackTimer;
  Timer? _retryTimer;

  SpotterVoiceListener({SpeechToText? stt}) : _stt = stt ?? SpeechToText();

  void Function(String partial)? _onPartial;
  void Function(String finalText)? _onFinal;
  void Function(double level)? _onSoundLevel;
  void Function(bool listening)? _onListeningChanged;
  void Function(String hint)? _onStatusHint;
  void Function(String error)? _onError;

  bool get isAvailable => _available;
  bool get isListening => _listening;

  bool get _isDesktopUnsupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux);

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// True on platforms where native/web speech recognition is supported.
  bool get isPlatformSupported => !_isDesktopUnsupported;

  void _bindSingletonCallbacks() {
    _stt.statusListener = _handleStatus;
    _stt.errorListener = _handleError;
  }

  void _handleStatus(String status) {
    final active = status == SpeechToText.listeningStatus;
    if (_listening != active) {
      _listening = active;
      _onListeningChanged?.call(active);
    }
    // Some Android OEMs finish with 'done' / 'notListening' after partial results
    // without setting result.finalResult == true; wait 1000 ms so cloud finals
    // aren't clipped, then deliver the best transcript once.
    if (!active && !_emittedFinal && _latestRecognized.isNotEmpty) {
      final token = _sessionId;
      _doneFallbackTimer?.cancel();
      _doneFallbackTimer = Timer(const Duration(milliseconds: 1000), () {
        if (token == _sessionId &&
            !_emittedFinal &&
            _latestRecognized.isNotEmpty) {
          _deliverFinal(_latestRecognized);
        }
      });
    }
  }

  void _resolvePendingRetry(bool value) {
    final comp = _pendingRetryCompleter;
    _pendingRetryCompleter = null;
    if (comp != null && !comp.isCompleted) {
      comp.complete(value);
    }
  }

  void _handleError(dynamic err) {
    _doneFallbackTimer?.cancel();
    final token = _sessionId;
    final msg = (err.errorMsg as String? ?? '').trim();

    if (!_emittedFinal && _latestRecognized.isNotEmpty) {
      _deliverFinal(_latestRecognized);
      return;
    }

    // Single automatic retry on transient Android error_busy
    if (msg == 'error_busy' && !_retriedBusy && _onFinal != null) {
      _retriedBusy = true;
      _listening = false;
      _retryTimer?.cancel();
      final retryComp = Completer<bool>();
      _resolvePendingRetry(false);
      _pendingRetryCompleter = retryComp;
      _retryTimer = Timer(const Duration(milliseconds: 320), () {
        if (identical(_pendingRetryCompleter, retryComp)) {
          _pendingRetryCompleter = null;
        }
        if (token != _sessionId || _emittedFinal) {
          if (!retryComp.isCompleted) retryComp.complete(false);
          return;
        }
        unawaited(() async {
          try {
            await _stt.cancel();
          } catch (_) {}
          if (token != _sessionId || _emittedFinal) {
            if (!retryComp.isCompleted) retryComp.complete(false);
            return;
          }
          final ok =
              await _startNativeListen(token, onDevice: _useOnDeviceFallback);
          if (!retryComp.isCompleted) retryComp.complete(ok);
        }());
      });
      return;
    }

    // Automatic on-device fallback on error_network / error_network_timeout
    if ((msg == 'error_network' || msg == 'error_network_timeout') &&
        !_retriedOnDevice &&
        !_currentAttemptOnDevice &&
        _onFinal != null) {
      _retriedOnDevice = true;
      _listening = false;
      _retryTimer?.cancel();
      final retryComp = Completer<bool>();
      _resolvePendingRetry(false);
      _pendingRetryCompleter = retryComp;
      _retryTimer = Timer(const Duration(milliseconds: 180), () {
        if (identical(_pendingRetryCompleter, retryComp)) {
          _pendingRetryCompleter = null;
        }
        if (token != _sessionId || _emittedFinal) {
          if (!retryComp.isCompleted) retryComp.complete(false);
          return;
        }
        unawaited(() async {
          final ok = await _startNativeListen(token, onDevice: true);
          if (!retryComp.isCompleted) retryComp.complete(ok);
        }());
      });
      return;
    }

    // If an on-device attempt failed with an error, don't leave future sessions stuck offline
    if (_currentAttemptOnDevice &&
        msg != 'error_no_match' &&
        msg != 'error_speech_timeout') {
      _useOnDeviceFallback = false;
    }

    _listening = false;
    _resolvePendingRetry(false);
    _onListeningChanged?.call(false);

    if (msg == 'error_no_match' || msg == 'error_speech_timeout') {
      _onStatusHint?.call(
        'No capté tu voz · Acércate un poco o toca "Hablar" de nuevo',
      );
      return;
    }
    if (msg.isNotEmpty) {
      _onError?.call(msg);
    }
  }

  void _deliverFinal(String text) {
    final cleaned = text.trim();
    if (_emittedFinal) return;
    _emittedFinal = true;
    // Never latch `_useOnDeviceFallback = true` permanently: transient network
    // blips recover in-session via onDevice, while subsequent sessions restore
    // full cloud Spanish accuracy automatically.
    _doneFallbackTimer?.cancel();
    _retryTimer?.cancel();
    _resolvePendingRetry(cleaned.isNotEmpty);
    _listening = false;
    _onListeningChanged?.call(false);
    if (cleaned.isNotEmpty) {
      _onFinal?.call(cleaned);
    } else {
      _onStatusHint?.call(
        'No capté tu voz · Acércate un poco o toca "Hablar" de nuevo',
      );
    }
  }

  Future<bool> initialize({
    void Function(bool listening)? onListeningChanged,
    void Function(String error)? onError,
  }) async {
    _onListeningChanged = onListeningChanged;
    _onError = onError;

    // CRITICAL Windows/Linux crash fix: never touch speech_to_text_windows
    if (_isDesktopUnsupported) {
      _available = false;
      return false;
    }

    try {
      if (_stt.isAvailable) {
        // Re-bind callbacks on the SpeechToText singleton so reopening
        // FormScannerScreen never routes events to a disposed state.
        _bindSingletonCallbacks();
        _available = true;
      } else {
        _available = await _stt.initialize(
          onStatus: _handleStatus,
          onError: _handleError,
          options: [SpeechToText.androidNoBluetooth],
        );
        if (_available) {
          _bindSingletonCallbacks();
        }
      }

      if (_available && !_localeResolved) {
        _localeResolved = true;
        if (_isAndroid) {
          // CRITICAL Android 13–16 crash fix: completely skip _stt.locales()!
          // Calling locales() invokes recognizer.destroy() on a background thread
          // inside speech_to_text 7.5.0, throwing a native RuntimeException.
          _localeId = _defaultLocale;
        } else {
          try {
            final locales = await _stt
                .locales()
                .timeout(const Duration(milliseconds: 1200));
            final esEs = locales.where((l) {
              final id = l.localeId.toLowerCase().replaceAll('_', '-');
              return id == 'es-es' || id.startsWith('es-es-');
            });
            if (esEs.isNotEmpty) {
              _localeId = esEs.first.localeId.replaceAll('_', '-');
            } else {
              final anyEs = locales.where(
                (l) => l.localeId.toLowerCase().startsWith('es'),
              );
              if (anyEs.isNotEmpty) {
                _localeId = anyEs.first.localeId.replaceAll('_', '-');
              } else {
                _localeId = _defaultLocale;
              }
            }
          } catch (_) {
            _localeId = _defaultLocale;
          }
        }
      }
    } catch (_) {
      _available = false;
    }
    return _available;
  }

  Future<bool> startListening({
    required void Function(String partial) onPartial,
    required void Function(String finalText) onFinal,
    void Function(double level)? onSoundLevel,
    void Function(bool listening)? onListeningChanged,
    void Function(String hint)? onStatusHint,
    void Function(String error)? onError,
    Duration initialPauseFor = const Duration(seconds: 7),
  }) async {
    _onPartial = onPartial;
    _onFinal = onFinal;
    _onSoundLevel = onSoundLevel;
    _onStatusHint = onStatusHint;
    _activeInitialPause = initialPauseFor;

    final ready = await initialize(
      onListeningChanged: onListeningChanged,
      onError: onError,
    );
    if (!ready) return false;

    final token = ++_sessionId;
    _latestRecognized = '';
    _emittedFinal = false;
    _shortenedPauseFor = false;
    _retriedBusy = false;
    _retriedOnDevice = false;
    // Allow transient error_network on-device fallback to reset cleanly on new sessions
    _useOnDeviceFallback = false;
    _doneFallbackTimer?.cancel();
    _retryTimer?.cancel();
    _resolvePendingRetry(false);

    return _startNativeListen(token, onDevice: _useOnDeviceFallback);
  }

  Future<bool> _startNativeListen(int token, {required bool onDevice}) async {
    _currentAttemptOnDevice = onDevice;
    try {
      await _stt.listen(
        onResult: (res) {
          if (token != _sessionId) return;
          final words = res.recognizedWords.trim();
          // Never overwrite non-empty _latestRecognized with "" on an empty finalResult
          if (words.isNotEmpty) {
            _latestRecognized = words;
            _onPartial?.call(words);
          }

          // Two-stage timeout: once speech begins from 2 m away, shorten
          // pauseFor from 7s to 1.8s for snappy conversational turn-taking.
          if (!_shortenedPauseFor && words.isNotEmpty && _stt.isListening) {
            _shortenedPauseFor = true;
            try {
              _stt.changePauseFor(const Duration(milliseconds: 1800));
            } catch (_) {}
          }

          if (res.finalResult && !_emittedFinal) {
            final best = words.isNotEmpty ? words : _latestRecognized;
            _deliverFinal(best);
          }
        },
        onSoundLevelChange: _onSoundLevel,
        listenOptions: SpeechListenOptions(
          localeId: _localeId,
          partialResults: true,
          cancelOnError: true,
          onDevice: onDevice,
          listenMode: ListenMode.dictation,
          listenFor: const Duration(seconds: 20),
          pauseFor: _activeInitialPause,
        ),
      );

      // If an immediate error_busy/error_network already queued an automatic retry,
      // await that retry's result instead of prematurely failing startListening().
      if (_pendingRetryCompleter != null && token == _sessionId) {
        return await _pendingRetryCompleter!.future;
      }

      // Verify native recognizer actually started listening so UI never freezes in "Oigo…"
      for (int attempt = 0;
          attempt < 6 &&
              !_stt.isListening &&
              !_emittedFinal &&
              _pendingRetryCompleter == null &&
              token == _sessionId;
          attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
      if (token != _sessionId) return false;
      if (_pendingRetryCompleter != null) {
        return await _pendingRetryCompleter!.future;
      }
      if (!_stt.isListening && !_emittedFinal) {
        _listening = false;
        _onListeningChanged?.call(false);
        return false;
      }

      if (!_listening && !_emittedFinal) {
        _listening = true;
        _onListeningChanged?.call(true);
      }
      return true;
    } catch (_) {
      if (_pendingRetryCompleter != null && token == _sessionId) {
        return await _pendingRetryCompleter!.future;
      }
      _listening = false;
      _onListeningChanged?.call(false);
      _onError?.call('No se pudo activar el micrófono');
      return false;
    }
  }

  /// Stops listening early and returns any captured transcript once (preventing double delivery).
  Future<String?> stopAndFinalize() async {
    _doneFallbackTimer?.cancel();
    _retryTimer?.cancel();
    _resolvePendingRetry(false);
    _listening = false;
    final captured = (!_emittedFinal && _latestRecognized.isNotEmpty)
        ? _latestRecognized
        : null;
    _emittedFinal = true;
    _sessionId++;
    if (_isDesktopUnsupported) return captured;
    try {
      if (_stt.isListening) {
        await _stt.cancel();
      }
    } catch (_) {}
    return captured;
  }

  /// Cancels any active or retrying listen session immediately without delivering a late final.
  Future<void> cancel() async {
    _doneFallbackTimer?.cancel();
    _retryTimer?.cancel();
    _resolvePendingRetry(false);
    _listening = false;
    _emittedFinal = true;
    _sessionId++;
    if (_isDesktopUnsupported) return;
    try {
      if (_stt.isListening || _available) {
        await _stt.cancel();
      }
    } catch (_) {}
  }

  Future<void> stop() async {
    _doneFallbackTimer?.cancel();
    _retryTimer?.cancel();
    _resolvePendingRetry(false);
    _listening = false;
    if (_isDesktopUnsupported) return;
    try {
      if (_stt.isListening) {
        await _stt.stop();
      }
    } catch (_) {}
  }

  Future<void> dispose() async {
    _doneFallbackTimer?.cancel();
    _retryTimer?.cancel();
    _resolvePendingRetry(false);
    _sessionId++;
    _emittedFinal = true;
    _onPartial = null;
    _onFinal = null;
    _onSoundLevel = null;
    _onListeningChanged = null;
    _onStatusHint = null;
    _onError = null;
    if (_isDesktopUnsupported) return;
    if (identical(_stt.statusListener, _handleStatus)) {
      _stt.statusListener = null;
    }
    if (identical(_stt.errorListener, _handleError)) {
      _stt.errorListener = null;
    }
    if (_available || _stt.isAvailable) {
      try {
        await _stt.cancel();
      } catch (_) {}
    }
  }
}
