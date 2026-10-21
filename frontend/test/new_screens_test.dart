import 'dart:io';
import 'package:carvigym/config/theme.dart';
import 'package:carvigym/models/coach.dart';
import 'package:carvigym/models/progress.dart';
import 'package:carvigym/models/wrapped.dart';
import 'package:carvigym/providers/coach_provider.dart';
import 'package:carvigym/providers/progress_provider.dart';
import 'package:carvigym/providers/stats_provider.dart';
import 'package:carvigym/repositories/coach_repository.dart';
import 'package:carvigym/screens/coach/coach_screen.dart';
import 'package:carvigym/screens/progress/league_screen.dart';
import 'package:carvigym/screens/wrapped/wrapped_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timeago/timeago.dart' as timeago;

/// Renders the new screens at phone size with canned data; layout overflows fail the test.

class _FakeCoachRepository extends CoachRepository {
  final List<CoachMessage> messages;
  _FakeCoachRepository(this.messages) : super(Dio());

  @override
  Future<List<CoachMessage>> getMessages({int? conversationId}) async => messages;
}

/// Two saved chats; deleting fails as if the server were offline.
class _HistoryCoachRepository extends CoachRepository {
  _HistoryCoachRepository() : super(Dio());

  static const _chats = {
    1: [CoachMessage(conversationId: 1, role: 'user', content: '¿Qué entreno hoy?'),
        CoachMessage(conversationId: 1, role: 'assistant', content: 'Hoy toca **pierna**.')],
    2: [CoachMessage(conversationId: 2, role: 'user', content: '¿Qué ceno después de entrenar?'),
        CoachMessage(conversationId: 2, role: 'assistant', content: 'Proteína y algo de arroz.')],
  };

  @override
  Future<List<CoachConversation>> getConversations() async => [
    CoachConversation(id: 1, title: '¿Qué entreno hoy?', updatedAt: DateTime.now()),
    CoachConversation(id: 2, title: '¿Qué ceno después de entrenar?',
      updatedAt: DateTime.now().subtract(const Duration(days: 2))),
  ];

  @override
  Future<List<CoachMessage>> getMessages({int? conversationId}) async => _chats[conversationId ?? 1]!;

  @override
  Future<void> deleteConversation(int id) async =>
    throw DioException(requestOptions: RequestOptions(path: '/coach/conversations/$id'));
}

Wrapped _wrapped({int workouts = 9}) => Wrapped.fromJson({
  'year': 2026, 'month': 10, 'monthLabel': 'octubre 2026',
  'workouts': workouts, 'activeDays': workouts, 'minutes': 512, 'volume': 18400.0, 'sets': 140, 'reps': 1210,
  'longestWorkoutMinutes': 78, 'previousWorkouts': 6, 'previousVolume': 14100.0, 'volumeChangePct': 30,
  'topExerciseId': 1, 'topExercise': 'Press Banca', 'topExerciseSets': 28, 'topExerciseVolume': 5200.0,
  'topMuscles': [
    {'muscleGroup': 'CHEST', 'sets': 40}, {'muscleGroup': 'BACK', 'sets': 31}, {'muscleGroup': 'QUADRICEPS', 'sets': 22},
  ],
  'favoriteDay': 'MONDAY', 'favoriteTime': 'EVENING',
  'records': [
    {'exerciseId': 1, 'exerciseName': 'Press Banca', 'oneRM': 101.3, 'previous': 96.0},
    {'exerciseId': 13, 'exerciseName': 'Sentadilla', 'oneRM': 130.0, 'previous': 122.5},
  ],
  'longestStreak': 5, 'xpEarned': 2350, 'level': 7, 'volumePercentile': 82,
  'archetype': workouts == 0 ? 'En pausa' : 'Atleta completo',
  'archetypeDescription': 'Trabajas todo el cuerpo con equilibrio.',
});

/// The test engine's default font draws every glyph as a wide box; load the app's real fonts
/// so overflow checks measure what users see.
Future<void> _loadFonts() async {
  final families = {
    'Poppins': ['Regular', 'Medium', 'SemiBold', 'Bold'],
    'BarlowCondensed': ['SemiBold', 'Bold', 'ExtraBold'],
  };
  for (final entry in families.entries) {
    final loader = FontLoader(entry.key);
    for (final weight in entry.value) {
      final bytes = File('assets/fonts/${entry.key}-$weight.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }
}

Future<void> _pumpPhone(WidgetTester tester, Widget child, List<Override> overrides) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(overrides: overrides,
    child: MaterialApp(theme: AppTheme.darkTheme, home: child)));
  await tester.pump();
  await tester.pump(const Duration(seconds: 2));
}

/// Unmounts the screen and lets delayed entrance animations run out, so no timer outlives the test.
Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 10));
}

void main() {
  setUpAll(() async {
    await _loadFonts();
    timeago.setLocaleMessages('es', timeago.EsMessages());
  });

  testWidgets('Wrapped walks through every story without layout errors', (tester) async {
    await _pumpPhone(tester, const WrappedScreen(year: 2026, month: 10), [
      wrappedProvider.overrideWith((ref, period) async => _wrapped()),
    ]);
    expect(find.text('OCTUBRE'), findsOneWidget);

    final seen = <String>[];
    for (var i = 0; i < 9; i++) {
      await tester.tapAt(const Offset(350, 400));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(seconds: 2));
      for (final t in ['VECES', 'LEVANTASTE EN TOTAL', 'TU EJERCICIO ESTRELLA', 'RÉCORDS PERSONALES',
          'LOS LUNES', '82%', 'ATLETA COMPLETO', 'Compartir en el feed']) {
        if (find.text(t).evaluate().isNotEmpty) seen.add(t);
      }
    }
    expect(seen.toSet(), containsAll(['VECES', 'LEVANTASTE EN TOTAL', 'TU EJERCICIO ESTRELLA',
      'RÉCORDS PERSONALES', 'LOS LUNES', '82%', 'ATLETA COMPLETO', 'Compartir en el feed']));
    await _finish(tester);
  });

  testWidgets('Wrapped for an empty month goes straight to the archetype', (tester) async {
    await _pumpPhone(tester, const WrappedScreen(year: 2026, month: 10), [
      wrappedProvider.overrideWith((ref, period) async => _wrapped(workouts: 0)),
    ]);
    await tester.tapAt(const Offset(350, 400));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('EN PAUSA'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('Coach explains how to enable it without a key', (tester) async {
    await _pumpPhone(tester, const CoachScreen(), [
      coachStatusProvider.overrideWith((ref) async =>
        const CoachStatus(configured: false, provider: 'api.groq.com', model: 'openai/gpt-oss-120b')),
      coachRepositoryProvider.overrideWithValue(_FakeCoachRepository(const [])),
    ]);
    expect(find.text('Activa tu Coach IA'), findsOneWidget);
    expect(find.textContaining('console.groq.com'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('Coach renders a conversation with markdown bullets and bold', (tester) async {
    await _pumpPhone(tester, const CoachScreen(), [
      coachStatusProvider.overrideWith((ref) async =>
        const CoachStatus(configured: true, provider: 'api.groq.com', model: 'openai/gpt-oss-120b')),
      coachRepositoryProvider.overrideWithValue(_FakeCoachRepository(const [
        CoachMessage(role: 'user', content: '¿Qué entreno hoy?'),
        CoachMessage(role: 'assistant', content:
          'Hoy toca **tirón**: tu pecho está al 38 %.\n\n- **Remo con barra**: 4×8 con 62,5 kg\n- Dominadas: 3×8\n1. Calienta bien'),
      ])),
    ]);
    expect(find.text('¿Qué entreno hoy?'), findsOneWidget);
    expect(find.textContaining('Hoy toca', findRichText: true), findsOneWidget);
    expect(find.text('•'), findsNWidgets(2));
    expect(find.text('1.'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('Coach keeps every chat: new conversation, history and reopening an old one', (tester) async {
    await _pumpPhone(tester, const CoachScreen(), [
      coachStatusProvider.overrideWith((ref) async =>
        const CoachStatus(configured: true, provider: 'api.groq.com', model: 'openai/gpt-oss-120b')),
      coachRepositoryProvider.overrideWithValue(_HistoryCoachRepository()),
    ]);
    expect(find.textContaining('pierna', findRichText: true), findsOneWidget);

    await tester.tap(find.byTooltip('Nueva conversación'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Tu entrenador personal'), findsOneWidget);

    await tester.tap(find.byTooltip('Conversaciones guardadas'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Conversaciones'), findsOneWidget);
    expect(find.text('hace 2 días'), findsOneWidget);

    await tester.tap(find.text('¿Qué ceno después de entrenar?'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('arroz', findRichText: true), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('Coach warns when a saved chat cannot be deleted', (tester) async {
    await _pumpPhone(tester, const CoachScreen(), [
      coachStatusProvider.overrideWith((ref) async =>
        const CoachStatus(configured: true, provider: 'api.groq.com', model: 'openai/gpt-oss-120b')),
      coachRepositoryProvider.overrideWithValue(_HistoryCoachRepository()),
    ]);
    await tester.tap(find.byTooltip('Conversaciones guardadas'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Borrar').first);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.widgetWithText(ElevatedButton, 'Borrar'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('No se pudo borrar la conversación. Inténtalo de nuevo.'), findsOneWidget);
    expect(find.text('¿Qué ceno después de entrenar?'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('Coach welcome offers suggested questions', (tester) async {
    await _pumpPhone(tester, const CoachScreen(), [
      coachStatusProvider.overrideWith((ref) async =>
        const CoachStatus(configured: true, provider: 'api.groq.com', model: 'openai/gpt-oss-120b')),
      coachRepositoryProvider.overrideWithValue(_FakeCoachRepository(const [])),
    ]);
    expect(find.text('Tu entrenador personal'), findsOneWidget);
    expect(find.text('¿Qué entreno hoy?'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('League table shows zones and highlights me', (tester) async {
    final table = LeagueTable.fromJson({
      'league': 'GOLD', 'weekEndsAt': DateTime.now().add(const Duration(days: 3)).toIso8601String(),
      'promoteCount': 2, 'demoteCount': 1,
      'standings': [
        for (var i = 1; i <= 6; i++) {
          'position': i, 'userId': i, 'username': 'user$i', 'displayName': 'Atleta con nombre largo $i',
          'weekXp': 900 - i * 100, 'level': 10 - i, 'zone': i <= 2 ? 'PROMOTE' : i == 6 ? 'DEMOTE' : 'SAFE',
          'me': i == 3,
        },
      ],
    });
    await _pumpPhone(tester, const LeagueScreen(), [
      leagueProvider.overrideWith((ref) async => table),
      progressProvider.overrideWith((ref) async => Progress.fromJson({
        'level': {'level': 7, 'totalXp': 4200, 'levelXp': 300, 'levelXpNeeded': 800},
        'weekXp': 600, 'league': 'GOLD', 'leaguePosition': 3, 'leagueSize': 6,
      })),
    ]);
    expect(find.text('LIGA ORO'), findsOneWidget);
    expect(find.text('ZONA DE ASCENSO'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, -700));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Atleta con nombre largo 3 (tú)'), findsOneWidget);
    expect(find.text('ZONA DE DESCENSO'), findsOneWidget);
    await _finish(tester);
  });
}
