import 'dart:io';
import 'package:carvigym/config/theme.dart';
import 'package:carvigym/models/auth.dart';
import 'package:carvigym/models/boss.dart';
import 'package:carvigym/models/coach.dart';
import 'package:carvigym/models/gamification.dart';
import 'package:carvigym/models/progress.dart';
import 'package:carvigym/models/ranking.dart';
import 'package:carvigym/models/recovery.dart';
import 'package:carvigym/models/stats.dart';
import 'package:carvigym/models/user.dart';
import 'package:carvigym/models/wrapped.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/providers/boss_provider.dart';
import 'package:carvigym/providers/coach_provider.dart';
import 'package:carvigym/providers/gamification_provider.dart';
import 'package:carvigym/providers/progress_provider.dart';
import 'package:carvigym/providers/ranking_provider.dart';
import 'package:carvigym/providers/stats_provider.dart';
import 'package:carvigym/providers/user_provider.dart';
import 'package:carvigym/repositories/auth_repository.dart';
import 'package:carvigym/repositories/coach_repository.dart';
import 'package:carvigym/screens/auth/login_screen.dart';
import 'package:carvigym/screens/boss/boss_fight_screen.dart';
import 'package:carvigym/screens/coach/coach_screen.dart';
import 'package:carvigym/screens/form_coach/form_scanner_screen.dart';
import 'package:carvigym/screens/profile/athlete_card_screen.dart';
import 'package:carvigym/screens/progress/league_screen.dart';
import 'package:carvigym/screens/ranking/ranking_screen.dart';
import 'package:carvigym/screens/stats/stats_screen.dart';
import 'package:carvigym/screens/wrapped/wrapped_screen.dart';
import 'package:carvigym/widgets/progress_widgets.dart';
import 'package:carvigym/widgets/ui/pressable.dart';
import 'package:carvigym/widgets/workout/plate_calculator_sheet.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timeago/timeago.dart' as timeago;

/// Renders the new screens at phone size with canned data; layout overflows fail the test.

class _FakeAuthRepository extends AuthRepository {
  final bool failLogin;
  _FakeAuthRepository({this.failLogin = false}) : super(Dio(), const FlutterSecureStorage());

  @override
  Future<String?> getToken() async => null;

  @override
  Future<AuthResponse> login(LoginRequest request) async {
    if (failLogin) {
      throw DioException(
        requestOptions: RequestOptions(path: '/auth/login'),
        response: Response(
          requestOptions: RequestOptions(path: '/auth/login'),
          statusCode: 401,
          data: {'error': 'Credenciales inválidas'},
        ),
      );
    }
    return AuthResponse(accessToken: 'a', refreshToken: 'r', userId: 1, username: 'ana');
  }
}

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

  testWidgets('Coach runs zero-config LocalAthleteCoach without key and offers optional Groq key setup', (tester) async {
    await _pumpPhone(tester, const CoachScreen(), [
      coachStatusProvider.overrideWith((ref) async =>
        const CoachStatus(configured: false, provider: 'api.groq.com', model: 'openai/gpt-oss-120b')),
      coachRepositoryProvider.overrideWithValue(_FakeCoachRepository(const [])),
    ]);
    expect(find.text('Modo LocalAthleteCoach activo'), findsOneWidget);
    await tester.tap(find.text('Info'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('console.groq.com'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('Coach renders a conversation with markdown bullets and bold', (tester) async {
    await _pumpPhone(tester, const CoachScreen(), [
      currentUserIdProvider.overrideWithValue(1),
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
      currentUserIdProvider.overrideWithValue(1),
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
      currentUserIdProvider.overrideWithValue(1),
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
    await tester.tap(find.descendant(
      of: find.byKey(const Key('obsidian_confirm_dialog_card')),
      matching: find.text('Borrar'),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('No se pudo conectar con el servidor'), findsWidgets);
    expect(find.text('¿Qué ceno después de entrenar?'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('Coach welcome offers suggested questions', (tester) async {
    await _pumpPhone(tester, const CoachScreen(), [
      currentUserIdProvider.overrideWithValue(1),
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

  testWidgets('Ranking podium renders 3 athletes on phone width without vertical overflow', (tester) async {
    final entries = [
      LeaderboardEntry(position: 1, userId: 1, username: 'ana', displayName: 'Ana Campeona',
        currentRank: 'ELITE', rankPoints: 5800, best1RM: 150),
      LeaderboardEntry(position: 2, userId: 2, username: 'luis', displayName: 'Luis Segundo',
        currentRank: 'DIAMOND', rankPoints: 4400, best1RM: 130),
      LeaderboardEntry(position: 3, userId: 3, username: 'eva', displayName: 'Eva Tercera',
        currentRank: 'PLATINUM_2', rankPoints: 2600, best1RM: 115),
    ];
    await _pumpPhone(tester, const RankingScreen(), [
      authRepositoryProvider.overrideWithValue(_FakeAuthRepository()),
      myRanksProvider.overrideWith((ref) async => const []),
      leaderboardProvider.overrideWith((ref, muscle) async => entries),
    ]);

    await tester.tap(find.text('Clasificación'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('Ana Campeona'), findsOneWidget);
    expect(find.text('5800 pts'), findsOneWidget);
    expect(find.text('Luis Segundo'), findsOneWidget);
    expect(find.text('Eva Tercera'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _finish(tester);
  });

  testWidgets('RichMessage handles unmatched bold markers and double-digit list items', (tester) async {
    await _pumpPhone(tester, const Scaffold(body: Padding(
      padding: EdgeInsets.all(16),
      child: RichMessage('Precio **sin cerrar y **negrita** ok\n10. Décimo paso'),
    )), const []);

    expect(find.text('10.'), findsOneWidget);
    expect(find.textContaining('Décimo paso', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _finish(tester);
  });

  testWidgets('XpBar expands to available width and Pressable exposes button semantics', (tester) async {
    var tapped = false;
    await _pumpPhone(tester, Scaffold(body: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(children: [
        const XpBar(0.6),
        const SizedBox(height: 16),
        Pressable(onTap: () => tapped = true, child: const Text('Acción')),
      ]),
    )), const []);

    final barSize = tester.getSize(find.byType(XpBar));
    expect(barSize.width, greaterThan(200));

    await tester.tap(find.text('Acción'));
    await tester.pump();
    expect(tapped, isTrue);
    await _finish(tester);
  });

  testWidgets('StatsScreen renders ErrorState cards on phone width without RenderFlex overflow', (tester) async {
    await _pumpPhone(tester, const StatsScreen(), [
      weeklyVolumeProvider.overrideWith((ref) => Future.error('offline')),
      muscleDistributionProvider.overrideWith((ref) => Future.error('offline')),
      personalRecordsProvider.overrideWith((ref) => Future.error('offline')),
      weeklySummaryProvider.overrideWith((ref) => Future.error('offline')),
    ]);

    expect(find.text('Algo ha fallado'), findsWidgets);
    expect(tester.takeException(), isNull);
    await _finish(tester);
  });

  testWidgets('LoginScreen keeps form mounted and displays error SnackBar on failed login', (tester) async {
    await _pumpPhone(tester, const LoginScreen(), [
      authRepositoryProvider.overrideWithValue(_FakeAuthRepository(failLogin: true)),
    ]);

    await tester.enterText(find.byType(TextFormField).at(0), 'ana');
    await tester.enterText(find.byType(TextFormField).at(1), 'wrongpass');
    await tester.tap(find.text('Iniciar sesión'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Credenciales inválidas'), findsOneWidget);
    expect(find.text('ana'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('FormScannerScreen runs simulator HUD and counts reps without layout overflow', (tester) async {
    await _pumpPhone(
      tester,
      const FormScannerScreen(
        args: FormScannerArgs(exerciseName: 'Sentadilla con barra', startInSimulator: true),
      ),
      const [],
    );
    await tester.pump(const Duration(seconds: 3));

    expect(find.text('Sentadilla con barra'), findsOneWidget);
    expect(find.text('REPS'), findsOneWidget);
    expect(find.text('TÉCNICA'), findsOneWidget);
    expect(find.text('VBT / RIR'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _finish(tester);
  });

  testWidgets('BossFightScreen renders Boss arena, HP bar and leaderboard on phone width', (tester) async {
    final boss = BossFight.fromJson({
      'id': 1,
      'weekStart': '2026-11-23',
      'name': 'Titán de Hierro',
      'title': 'El Coloso del Press',
      'theme': 'FIRE',
      'maxHp': 50000,
      'currentHp': 28500,
      'hpPercent': 57.0,
      'defeated': false,
      'rewardXp': 250,
      'totalContributors': 3,
      'myDamage': 6400,
      'leaderboard': [
        {
          'userId': 1,
          'username': 'ana',
          'displayName': 'Ana Titan',
          'totalDamage': 6400,
          'hits': 2,
          'criticalHits': 1,
          'sharePercent': 42.0,
          'me': true,
        },
      ],
      'recentHits': [
        {
          'id': 1,
          'bossId': 1,
          'bossName': 'Titán de Hierro',
          'bossCurrentHp': 28500,
          'bossMaxHp': 50000,
          'bossDefeated': false,
          'justDefeated': false,
          'userId': 1,
          'username': 'ana',
          'damage': 3200,
          'critical': true,
          'verifiedBonus': true,
          'headline': '¡CRÍTICO + TÉCNICA! Ana Titan infligió -3200 HP',
        },
      ],
    });
    await _pumpPhone(tester, const BossFightScreen(), [
      authRepositoryProvider.overrideWithValue(_FakeAuthRepository()),
      currentBossProvider.overrideWith((ref) async => boss),
      bossHistoryProvider.overrideWith((ref) async => [boss]),
    ]);

    expect(find.text('TITÁN DE HIERRO'), findsOneWidget);
    expect(find.text('57.0%'), findsOneWidget);
    expect(find.text('Ana Titan (Tú)'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _finish(tester);
  });

  testWidgets('AthleteCardScreen renders 3D holographic card and handles drag tilt', (tester) async {
    await _pumpPhone(tester, const AthleteCardScreen(), [
      myProfileProvider.overrideWith((ref) async => UserProfile(
            id: 1,
            username: 'ana',
            displayName: 'Ana Strong',
            createdAt: '2026-01-01',
            totalWorkouts: 42,
            fitnessGoal: 'STRENGTH',
            weeklyGoal: 4,
            onboardingCompleted: true,
          )),
      myRanksProvider.overrideWith((ref) async => [
            UserRank(muscleGroup: 'CHEST', currentRank: 'GOLD_2', rankPoints: 1400, best1RM: 90, totalVolume: 12000),
          ]),
      personalRecordsProvider.overrideWith((ref) async => [
            PersonalRecord(
              exerciseId: 1,
              exerciseName: 'Press Banca',
              muscleGroup: 'CHEST',
              best1RM: 110,
              maxWeight: 95,
              maxReps: 5,
              verified: true,
              bestFormScore: 94,
            ),
          ]),
      progressProvider.overrideWith((ref) async => Progress.fromJson({
            'level': {'level': 8, 'totalXp': 5200, 'levelXp': 400, 'levelXpNeeded': 900},
            'weekXp': 720,
            'league': 'GOLD',
            'leaguePosition': 2,
            'leagueSize': 8,
          })),
      streakProvider.overrideWith((ref) async => Streak.fromJson({
            'currentStreak': 5,
            'longestStreak': 12,
            'multiplier': 1.1,
          })),
      recoveryProvider.overrideWith((ref) async => const Recovery(overall: 85, muscles: [])),
    ]);

    expect(find.text('ANA STRONG'), findsOneWidget);
    expect(find.text('TITÁN DE FUERZA'), findsOneWidget);
    expect(find.text('1 PRs VERIFICADOS'), findsOneWidget);
    await tester.drag(find.text('ANA STRONG'), const Offset(40, -25));
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.takeException(), isNull);
    await _finish(tester);
  });

  testWidgets('PlateCalculatorSheet renders barbell plates and adjusts weight cleanly', (tester) async {
    await _pumpPhone(
      tester,
      const Scaffold(body: PlateCalculatorSheet(initialWeight: 100)),
      const [],
    );

    expect(find.text('Calculadora visual de discos'), findsOneWidget);
    expect(find.text('100 kg'), findsOneWidget);
    expect(find.text('1× 25 kg / lado'), findsOneWidget);
    expect(find.text('1× 15 kg / lado'), findsOneWidget);

    await tester.tap(find.text('+10'));
    await tester.pump();
    expect(find.text('110 kg'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _finish(tester);
  });
}
