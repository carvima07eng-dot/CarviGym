import 'dart:async';
import 'dart:io';
import 'package:carvigym/config/theme.dart';
import 'package:carvigym/models/coaching.dart';
import 'package:carvigym/models/organization.dart';
import 'package:carvigym/models/program.dart';
import 'package:carvigym/models/routine.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/providers/coaching_provider.dart';
import 'package:carvigym/providers/organization_provider.dart';
import 'package:carvigym/providers/routine_provider.dart';
import 'package:carvigym/repositories/coaching_repository.dart';
import 'package:carvigym/repositories/organization_repository.dart';
import 'package:carvigym/screens/club/b2b_dashboard_screen.dart';
import 'package:carvigym/screens/club/client_dossier_screen.dart';
import 'package:carvigym/screens/club/club_hub_screen.dart';
import 'package:carvigym/services/report_exporter.dart';
import 'package:carvigym/widgets/ui/animated_counter.dart';
import 'package:carvigym/widgets/ui/shimmer_skeleton.dart';
import 'package:carvigym/widgets/ui/states.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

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

Future<void> _pumpViewport(
  WidgetTester tester,
  Widget child, {
  required List<Override> overrides,
  Size logicalSize = const Size(360, 640),
  double textScale = 1.25,
  bool disableAnimations = false,
}) async {
  tester.view.physicalSize = logicalSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        builder: (context, appChild) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: appChild!,
        ),
        home: child,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> _cleanup(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

DioException _dioError(int statusCode, Map<String, dynamic> data) => DioException(
      requestOptions: RequestOptions(path: '/test'),
      type: DioExceptionType.badResponse,
      response: Response(
        requestOptions: RequestOptions(path: '/test'),
        statusCode: statusCode,
        data: data,
      ),
    );

class _Wave4bOrgRepo extends OrganizationRepository {
  _Wave4bOrgRepo() : super(Dio());

  int createRecurringCalls = 0;
  Map<String, dynamic>? lastRecurringArgs;

  int markAttendanceCalls = 0;
  final List<({int orgId, int classId, int userId, bool attended})> attendanceHistory = [];
  bool failAttendanceWith403 = false;

  int exportQrPosterCalls = 0;
  bool failQrPosterWith403 = false;
  String qrPosterHtml =
      '<!DOCTYPE html><html lang="es"><head><title>Cartel QR · Solar Fitness Club</title></head><body>CGJOIN:GYM-SOLAR</body></html>';

  late ClassRoster rosterState;
  bool failNextRosterFetchWith403 = false;
  int getRosterCalls = 0;

  @override
  Future<List<GymClassItem>> createRecurringClasses(
    int orgId, {
    required String title,
    String? description,
    required String category,
    required String coachName,
    int? coachUserId,
    String? room,
    int capacity = 20,
    int durationMinutes = 50,
    required String startDate,
    required String startTimeOfDay,
    required List<int> daysOfWeek,
    int weeks = 4,
  }) async {
    createRecurringCalls++;
    lastRecurringArgs = {
      'orgId': orgId,
      'title': title,
      'category': category,
      'coachName': coachName,
      'room': room,
      'capacity': capacity,
      'durationMinutes': durationMinutes,
      'startDate': startDate,
      'startTimeOfDay': startTimeOfDay,
      'daysOfWeek': daysOfWeek,
      'weeks': weeks,
    };
    final count = daysOfWeek.length * weeks;
    return List.generate(
      count,
      (i) => GymClassItem(
        id: 700 + i,
        title: title,
        category: category,
        coachName: coachName,
        room: room,
        startTime: DateTime.now().add(Duration(days: i + 1)),
        durationMinutes: durationMinutes,
        capacity: capacity,
        confirmedCount: 0,
        waitlistCount: 0,
        full: false,
        recurrenceGroupId: 'rec-group-1',
      ),
    );
  }

  @override
  Future<ClassRoster> getClassRoster(int orgId, int classId) async {
    getRosterCalls++;
    if (failNextRosterFetchWith403) {
      failNextRosterFetchWith403 = false;
      throw _dioError(403, {'error': 'Acceso denegado a la lista de asistencia.'});
    }
    return rosterState;
  }

  @override
  Future<ClassRoster> markClassAttendance(
    int orgId,
    int classId, {
    required int userId,
    required bool attended,
  }) async {
    markAttendanceCalls++;
    attendanceHistory.add((orgId: orgId, classId: classId, userId: userId, attended: attended));
    if (failAttendanceWith403) {
      throw _dioError(403, {'error': 'Sin permisos de staff para registrar asistencia.'});
    }
    final nextStatus = attended ? 'ATTENDED' : 'NO_SHOW';
    final updatedAttendees = rosterState.attendees.map((a) {
      if (a.userId != userId) return a;
      return ClassAttendee(
        userId: a.userId,
        displayName: a.displayName,
        username: a.username,
        profileImageUrl: a.profileImageUrl,
        status: nextStatus,
        membershipStatus: a.membershipStatus,
        bookedAt: a.bookedAt,
        attendanceMarkedAt: DateTime.now(),
      );
    }).toList();
    var confirmed = 0;
    var waitlist = 0;
    var attendedCnt = 0;
    var noShowCnt = 0;
    for (final a in updatedAttendees) {
      switch (a.status) {
        case 'CONFIRMED':
          confirmed++;
        case 'WAITLISTED':
          waitlist++;
        case 'ATTENDED':
          attendedCnt++;
        case 'NO_SHOW':
          noShowCnt++;
      }
    }
    rosterState = ClassRoster(
      classInfo: rosterState.classInfo,
      confirmedCount: confirmed,
      waitlistCount: waitlist,
      attendedCount: attendedCnt,
      noShowCount: noShowCnt,
      attendees: updatedAttendees,
    );
    return rosterState;
  }

  @override
  Future<String> exportQrPosterHtml(int orgId) async {
    exportQrPosterCalls++;
    if (failQrPosterWith403) {
      throw _dioError(403, {'error': 'Tu membresía de personal no está activa.'});
    }
    return qrPosterHtml;
  }
}

class _ConcurrentAttendanceOrgRepo extends _Wave4bOrgRepo {
  final Map<int, Completer<ClassRoster>> pendingCompleters = {};

  @override
  Future<ClassRoster> markClassAttendance(
    int orgId,
    int classId, {
    required int userId,
    required bool attended,
  }) {
    markAttendanceCalls++;
    attendanceHistory.add((orgId: orgId, classId: classId, userId: userId, attended: attended));
    final completer = Completer<ClassRoster>();
    pendingCompleters[userId] = completer;
    return completer.future;
  }
}

class _Wave4bCoachingRepo extends CoachingRepository {
  _Wave4bCoachingRepo() : super(Dio());

  int assignProgramCalls = 0;
  Map<String, dynamic>? lastAssignProgramArgs;
  bool failAssignWithPlanUpgrade = false;
  bool failAssignWithServerError = false;

  @override
  Future<TrainingProgram> assignProgram(
    int orgId,
    int clientUserId, {
    required String goal,
    String? name,
    String? description,
    int durationWeeks = 6,
    int daysPerWeek = 4,
    String? experienceLevel,
    bool includeDeloadWeek = true,
    String? coachNote,
  }) async {
    assignProgramCalls++;
    lastAssignProgramArgs = {
      'orgId': orgId,
      'clientUserId': clientUserId,
      'goal': goal,
      'name': name,
      'durationWeeks': durationWeeks,
      'daysPerWeek': daysPerWeek,
      'includeDeloadWeek': includeDeloadWeek,
      'coachNote': coachNote,
    };
    if (failAssignWithPlanUpgrade) {
      throw _dioError(403, {
        'code': 'PLAN_UPGRADE_REQUIRED',
        'error': 'La asignación de Mesociclos IA requiere Plan Pro o superior.',
        'feature': 'COACHING_CRM',
        'requiredTier': 'PRO',
      });
    }
    if (failAssignWithServerError) {
      throw _dioError(500, {'error': 'Error temporal generando el mesociclo IA.'});
    }
    return TrainingProgram(
      id: 404,
      userId: clientUserId,
      organizationId: orgId,
      assignedByUserId: 5,
      assignedByName: 'Coach Sara',
      name: name ?? 'Mesociclo IA',
      goal: goal,
      durationWeeks: durationWeeks,
      daysPerWeek: daysPerWeek,
      deloadWeek: includeDeloadWeek ? durationWeeks : null,
      active: true,
      totalDays: durationWeeks * daysPerWeek,
    );
  }
}

B2bDashboard _sampleDash({
  String orgType = 'GYM',
  String myRole = 'OWNER',
  String brandColor = '#7C5CFF',
}) =>
    B2bDashboard.fromJson({
      'organization': {
        'id': 2,
        'name': 'Solar Fitness Club',
        'slug': 'solar-fitness',
        'orgType': orgType,
        'inviteCode': 'GYM-SOLAR',
        'tagline': 'Entrena al máximo nivel',
        'brandColor': brandColor,
        'secondaryColor': '#00D9FF',
        'subscriptionTier': 'PRO',
        'effectiveSubscriptionTier': 'PRO',
        'billingCycle': 'ANNUAL',
        'maxMembers': 500,
        'maxStaffSeats': 15,
        'maxCapacity': 80,
        'monthlyFeeEur': 55.0,
        'memberCount': 120,
        'currentOccupancy': 28,
        'myRole': myRole,
        'myMembershipStatus': 'ACTIVE',
        'myPassToken': 'TOK-SOLAR',
        'myQrPayload': 'CGPASS:GYM-SOLAR:TOK-SOLAR',
      },
      'totalMembers': 120,
      'activeMembers': 104,
      'trialMembers': 6,
      'expiredMembers': 10,
      'estimatedMrrEur': 6420.0,
      'mrrAtRiskEur': 440.0,
      'saasPlanMonthlyEur': 249.0,
      'liveOccupancy': 28,
      'occupancyPercent': 35,
      'checkInsToday': 52,
      'checkInsLast7Days': 310,
      'retentionRatePct': 91.0,
      'activeParticipationPct': 84.0,
      'avgVerifiedFormScore': 92,
      'atRiskCount': 2,
      'members': const [],
      'atRiskMembers': const [],
      'recentCheckIns': const [],
      'departments': const [],
      'peakHours': const [
        {'hour': 9, 'label': '09:00', 'checkIns': 14},
        {'hour': 19, 'label': '19:00', 'checkIns': 28},
      ],
    });

GymClassItem _sampleClass({String? recurrenceGroupId = 'rec-1'}) => GymClassItem(
      id: 77,
      title: 'CrossTraining Pro',
      category: 'HIIT',
      coachName: 'Coach Ana',
      room: 'Box Norte',
      startTime: DateTime.now().add(const Duration(hours: 2)),
      durationMinutes: 50,
      capacity: 16,
      confirmedCount: 3,
      waitlistCount: 1,
      full: false,
      recurrenceGroupId: recurrenceGroupId,
    );

ClassRoster _sampleRoster(GymClassItem cls) => ClassRoster(
      classInfo: cls,
      confirmedCount: 1,
      attendedCount: 1,
      noShowCount: 1,
      waitlistCount: 1,
      attendees: const [
        ClassAttendee(
          userId: 101,
          displayName: 'Carlos Vega',
          username: 'carlos',
          status: 'CONFIRMED',
          membershipStatus: 'ACTIVE',
        ),
        ClassAttendee(
          userId: 102,
          displayName: 'Lucía Sanz',
          username: 'lucia',
          status: 'ATTENDED',
          membershipStatus: 'ACTIVE',
        ),
        ClassAttendee(
          userId: 103,
          displayName: 'Mario Ruiz',
          username: 'mario',
          status: 'NO_SHOW',
          membershipStatus: 'EXPIRED',
        ),
        ClassAttendee(
          userId: 104,
          displayName: 'Elena Gil',
          username: 'elena',
          status: 'WAITLISTED',
          membershipStatus: 'ACTIVE',
        ),
      ],
    );

ClientDossier _sampleDossier() => const ClientDossier(
      organizationId: 2,
      userId: 10,
      username: 'sofia',
      displayName: 'Sofía López',
      fitnessGoal: 'HYPERTROPHY',
      experienceLevel: 'INTERMEDIATE',
      membershipStatus: 'ACTIVE',
      assignedCoachUserId: 5,
      assignedCoachName: 'Coach Sara',
      targetWorkoutsPerWeek: 4,
      targetWeightKg: 64.0,
      targetCalories: 2300,
      targetProteinG: 145,
      currentStreak: 9,
      wellnessConsentGranted: true,
    );

void main() {
  setUpAll(() async {
    await _loadFonts();
    await initializeDateFormatting('es');
  });

  group('1. Recurring Class Schedule Generator (_CreateClassSheet)', () {
    testWidgets('validates empty weekdays, bad HH:mm, batch >40 and submits createRecurringClasses cleanly at 360x640 @ 1.25x',
        (tester) async {
      final repo = _Wave4bOrgRepo();
      final dash = _sampleDash();
      var detailFetches = 0;

      await _pumpViewport(
        tester,
        const B2bDashboardScreen(orgId: 2),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          organizationRepositoryProvider.overrideWithValue(repo),
          b2bDashboardProvider.overrideWith((ref, id) async => dash),
          organizationDetailProvider.overrideWith((ref, id) async {
            detailFetches++;
            return OrganizationDetail(
              organization: dash.organization,
              occupancyPercent: 35,
              checkInsToday: 52,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            );
          }),
        ],
      );

      // Navigate to QR & Clases tab and open _CreateClassSheet
      await tester.tap(find.text('QR & Clases'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Programar clase'));
      await tester.pumpAndSettle();

      expect(find.text('Clase única'), findsOneWidget);
      expect(find.text('Serie recurrente (2–8 sem.)'), findsOneWidget);

      // Switch to recurring mode
      await tester.tap(find.text('Serie recurrente (2–8 sem.)'));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'Título'), 'CrossTraining Pro');
      await tester.enterText(find.widgetWithText(TextField, 'Sala'), 'Box Norte');
      await tester.enterText(find.widgetWithText(TextField, 'Plazas'), '22');
      await tester.enterText(find.widgetWithText(TextField, 'Duración (min)'), '55');

      // Deselect default L, X, V FilterChips -> 0 days selected -> validation must block submit!
      for (final day in const ['L', 'X', 'V']) {
        final chip = find.widgetWithText(FilterChip, day);
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.text('Programar serie recurrente'));
      await tester.tap(find.text('Programar serie recurrente'));
      await tester.pumpAndSettle();
      expect(find.text('Selecciona al menos un día de la semana'), findsOneWidget);
      expect(repo.createRecurringCalls, 0);

      // Test invalid HH:mm time format validation
      await tester.ensureVisible(find.widgetWithText(FilterChip, 'L'));
      await tester.tap(find.widgetWithText(FilterChip, 'L'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(TextField, 'Hora de inicio (HH:mm)'));
      await tester.enterText(find.widgetWithText(TextField, 'Hora de inicio (HH:mm)'), '25:99');
      await tester.ensureVisible(find.text('Programar serie recurrente'));
      await tester.tap(find.text('Programar serie recurrente'));
      await tester.pumpAndSettle();
      expect(find.text('Usa formato HH:mm (ej. 18:30)'), findsOneWidget);
      expect(repo.createRecurringCalls, 0);

      // Test batch > 40 guard (all 7 days x 8 weeks = 56 > 40)
      await tester.ensureVisible(find.widgetWithText(TextField, 'Hora de inicio (HH:mm)'));
      await tester.enterText(find.widgetWithText(TextField, 'Hora de inicio (HH:mm)'), '19:30');
      for (final day in const ['M', 'X', 'J', 'V', 'S', 'D']) {
        final chip = find.widgetWithText(FilterChip, day);
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, '8 sem.'));
      await tester.tap(find.widgetWithText(ChoiceChip, '8 sem.'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Programar serie recurrente'));
      await tester.tap(find.text('Programar serie recurrente'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Máximo 40 sesiones por lote'), findsOneWidget);
      expect(repo.createRecurringCalls, 0);

      // Select valid L + J for 6 weeks -> 12 classes
      for (final day in const ['M', 'X', 'V', 'S', 'D']) {
        final chip = find.widgetWithText(FilterChip, day);
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, '6 sem.'));
      await tester.tap(find.widgetWithText(ChoiceChip, '6 sem.'));
      await tester.pumpAndSettle();

      final fetchesBefore = detailFetches;
      await tester.ensureVisible(find.text('Programar serie recurrente'));
      await tester.tap(find.text('Programar serie recurrente'));
      await tester.pumpAndSettle();

      expect(repo.createRecurringCalls, 1);
      expect(repo.lastRecurringArgs!['title'], 'CrossTraining Pro');
      expect(repo.lastRecurringArgs!['room'], 'Box Norte');
      expect(repo.lastRecurringArgs!['capacity'], 22);
      expect(repo.lastRecurringArgs!['durationMinutes'], 55);
      expect(repo.lastRecurringArgs!['startTimeOfDay'], '19:30');
      expect(repo.lastRecurringArgs!['daysOfWeek'], [1, 4]);
      expect(repo.lastRecurringArgs!['weeks'], 6);
      expect(find.text('Se han programado 12 clases recurrentes'), findsOneWidget);
      expect(detailFetches, greaterThan(fetchesBefore));

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });
  });

  group('2. Live Class Attendance Roster Sheet (_ClassAttendanceRosterSheet)', () {
    testWidgets('renders confirmed/attended/no-show/waitlist, show-up % and toggles markClassAttendance(true/false)',
        (tester) async {
      final cls = _sampleClass();
      final repo = _Wave4bOrgRepo()..rosterState = _sampleRoster(cls);
      final dash = _sampleDash();
      var detailFetches = 0;

      await _pumpViewport(
        tester,
        const B2bDashboardScreen(orgId: 2),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          organizationRepositoryProvider.overrideWithValue(repo),
          b2bDashboardProvider.overrideWith((ref, id) async => dash),
          organizationDetailProvider.overrideWith((ref, id) async {
            detailFetches++;
            return OrganizationDetail(
              organization: dash.organization,
              occupancyPercent: 35,
              checkInsToday: 52,
              upcomingClasses: [cls],
              announcements: const [],
              leaderboard: const [],
            );
          }),
        ],
      );

      await tester.tap(find.text('QR & Clases'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Asistencia'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Asistencia'));
      await tester.pumpAndSettle();

      // KPIs & live show-up rate (1 attended out of 3 booked = 33%)
      expect(find.text('Control de Asistencia'), findsOneWidget);
      expect(find.text('Confirmados'), findsOneWidget);
      expect(find.text('Asistieron'), findsOneWidget);
      expect(find.text('Ausentes (No-Show)'), findsOneWidget);
      expect(find.text('Lista de espera'), findsOneWidget);
      expect(find.text('33%'), findsOneWidget);

      // Attendees rendered cleanly (including waitlist note)
      expect(find.text('Carlos Vega'), findsOneWidget);
      expect(find.text('Lucía Sanz'), findsOneWidget);
      expect(find.text('Mario Ruiz'), findsOneWidget);
      expect(find.text('Elena Gil'), findsOneWidget);
      expect(find.textContaining('En lista de espera'), findsOneWidget);
      // 3 non-waitlisted attendees -> 3 Asistió chips & 3 Ausente chips
      expect(find.widgetWithText(ChoiceChip, 'Asistió'), findsNWidgets(3));
      expect(find.widgetWithText(ChoiceChip, 'Ausente'), findsNWidgets(3));

      // Mark Carlos Vega (CONFIRMED) as Asistió (attended: true) -> 2/3 = 67%
      final detailBefore = detailFetches;
      final firstAsistio = find.widgetWithText(ChoiceChip, 'Asistió').first;
      await tester.ensureVisible(firstAsistio);
      await tester.tap(firstAsistio);
      await tester.pumpAndSettle();

      expect(repo.markAttendanceCalls, 1);
      expect(repo.attendanceHistory.last.userId, 101);
      expect(repo.attendanceHistory.last.attended, isTrue);
      expect(find.text('67%'), findsOneWidget);
      expect(detailFetches, greaterThan(detailBefore));

      // Flip Lucía Sanz (2nd attendee, ATTENDED) to Ausente (attended: false) -> 1/3 = 33%
      final secondAusente = find.widgetWithText(ChoiceChip, 'Ausente').at(1);
      await tester.ensureVisible(secondAusente);
      await tester.tap(secondAusente);
      await tester.pumpAndSettle();

      expect(repo.markAttendanceCalls, 2);
      expect(repo.attendanceHistory.last.userId, 102);
      expect(repo.attendanceHistory.last.attended, isFalse);
      expect(find.text('33%'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });

    testWidgets('handles empty attendees, 403 fetch error with ErrorState retry, and 403 mutation revert cleanly',
        (tester) async {
      final cls = _sampleClass(recurrenceGroupId: null);
      final repo = _Wave4bOrgRepo()
        ..failNextRosterFetchWith403 = true
        ..rosterState = ClassRoster(classInfo: cls);
      final dash = _sampleDash();

      await _pumpViewport(
        tester,
        const B2bDashboardScreen(orgId: 2),
        logicalSize: const Size(1280, 800),
        textScale: 1.0,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          organizationRepositoryProvider.overrideWithValue(repo),
          b2bDashboardProvider.overrideWith((ref, id) async => dash),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: dash.organization,
              occupancyPercent: 35,
              checkInsToday: 52,
              upcomingClasses: [cls],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
        ],
      );

      await tester.tap(find.text('QR & Clases'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Asistencia'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Asistencia'));
      await tester.pumpAndSettle();

      // 403 error renders ErrorState with Retry button
      expect(find.byType(ErrorState), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);

      // Tap Retry -> succeeds and renders EmptyState for 0 attendees
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text('Sin inscritos todavía'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);

      // Switch roster to 1 attendee + fail mutation with 403 -> shows error & reverts
      repo.rosterState = ClassRoster(
        classInfo: cls,
        confirmedCount: 1,
        attendees: const [
          ClassAttendee(
            userId: 201,
            displayName: 'Diego Martín',
            username: 'diego',
            status: 'CONFIRMED',
          ),
        ],
      );
      repo.failAttendanceWith403 = true;
      await tester.tap(find.byTooltip('Actualizar lista'));
      await tester.pumpAndSettle();
      expect(find.text('Diego Martín'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Asistió'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Sin permisos de staff'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });
  });

  group('3. Printable A4 Gym QR Wall Poster (Admin + Coach, Desktop + Mobile/Web preview)', () {
    testWidgets('Admin exports A4 QR Poster from _ExportReportSheet with savedPath != null and savedPath == null',
        (tester) async {
      final repo = _Wave4bOrgRepo();
      final dash = _sampleDash(myRole: 'OWNER');
      String? lastFilename;
      bool? lastOpenInBrowser;
      ExportSaveResult nextResult = const ExportSaveResult(
        savedPath: 'C:/Downloads/poster-qr-solar-fitness.html',
        opened: true,
      );

      await _pumpViewport(
        tester,
        B2bDashboardScreen(
          orgId: 2,
          exportRunner: ({required filename, required content, required openInBrowser}) async {
            lastFilename = filename;
            lastOpenInBrowser = openInBrowser;
            return nextResult;
          },
        ),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          organizationRepositoryProvider.overrideWithValue(repo),
          b2bDashboardProvider.overrideWith((ref, id) async => dash),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: dash.organization,
              occupancyPercent: 35,
              checkInsToday: 52,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
        ],
      );

      // 1. savedPath != null (Desktop save & open in browser)
      await tester.tap(find.byTooltip('Exportar informe ejecutivo'));
      await tester.pumpAndSettle();
      expect(find.text('Póster QR A4 para pared del club'), findsOneWidget);
      await tester.tap(find.text('Póster QR A4 para pared del club'));
      await tester.pumpAndSettle();

      expect(repo.exportQrPosterCalls, 1);
      expect(lastFilename, 'poster-qr-solar-fitness.html');
      expect(lastOpenInBrowser, isTrue);
      expect(find.textContaining('Póster QR A4 guardado en'), findsOneWidget);

      // 2. savedPath == null (Mobile/Web preview dialog — zero deactivated context crash!)
      nextResult = const ExportSaveResult(savedPath: null, copiedToClipboard: true);
      await tester.tap(find.byTooltip('Exportar informe ejecutivo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Póster QR A4 para pared del club'));
      await tester.pumpAndSettle();

      expect(repo.exportQrPosterCalls, 2);
      expect(find.text('Póster QR A4 · Solar Fitness Club'), findsOneWidget);
      expect(find.textContaining('CGJOIN:GYM-SOLAR'), findsOneWidget);
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });

    testWidgets('COACH (non-admin staff) sees and exports Póster QR A4 in _ExportReportSheet while admin CSV stays hidden',
        (tester) async {
      final repo = _Wave4bOrgRepo();
      final coachDash = _sampleDash(myRole: 'COACH');
      String? capturedFilename;

      await _pumpViewport(
        tester,
        B2bDashboardScreen(
          orgId: 2,
          exportRunner: ({required filename, required content, required openInBrowser}) async {
            capturedFilename = filename;
            return const ExportSaveResult(savedPath: null, copiedToClipboard: true);
          },
        ),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          currentUserIdProvider.overrideWithValue(5),
          organizationRepositoryProvider.overrideWithValue(repo),
          b2bDashboardProvider.overrideWith((ref, id) async => coachDash),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: coachDash.organization,
              occupancyPercent: 35,
              checkInsToday: 52,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
        ],
      );

      await tester.tap(find.byTooltip('Exportar informe ejecutivo'));
      await tester.pumpAndSettle();
      expect(find.text('KPIs y Roster (CSV)'), findsNothing);
      expect(find.text('Póster QR A4 para pared del club'), findsOneWidget);

      await tester.tap(find.text('Póster QR A4 para pared del club'));
      await tester.pumpAndSettle();

      expect(repo.exportQrPosterCalls, 1);
      expect(capturedFilename, 'poster-qr-solar-fitness.html');
      expect(find.text('Póster QR A4 · Solar Fitness Club'), findsOneWidget);
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });

    testWidgets('ClubHubScreen shows 1-tap Póster QR chip for staff (hidden for members) at 360x640 @ 1.25x',
        (tester) async {
      final repo = _Wave4bOrgRepo();
      final staffOrg = _sampleDash(myRole: 'COACH').organization;
      String? exportedFilename;

      await _pumpViewport(
        tester,
        ClubHubScreen(
          exportRunner: ({required filename, required content, required openInBrowser}) async {
            exportedFilename = filename;
            return const ExportSaveResult(
              savedPath: 'C:/Downloads/poster-qr-solar-fitness.html',
              opened: true,
            );
          },
        ),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          organizationRepositoryProvider.overrideWithValue(repo),
          myOrganizationsProvider.overrideWith((ref) async => [staffOrg]),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: staffOrg,
              occupancyPercent: 35,
              checkInsToday: 52,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
          orgChallengesProvider.overrideWith((ref, id) async => const []),
        ],
      );

      expect(find.text('Póster QR'), findsOneWidget);
      await tester.ensureVisible(find.text('Póster QR'));
      await tester.tap(find.text('Póster QR'));
      await tester.pumpAndSettle();

      expect(repo.exportQrPosterCalls, 1);
      expect(exportedFilename, 'poster-qr-solar-fitness.html');
      expect(find.textContaining('Póster QR A4 guardado en'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _cleanup(tester);

      // Staff with savedPath == null (Mobile/Web preview dialog)
      await _pumpViewport(
        tester,
        ClubHubScreen(
          exportRunner: ({required filename, required content, required openInBrowser}) async =>
              const ExportSaveResult(savedPath: null, copiedToClipboard: true),
        ),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          organizationRepositoryProvider.overrideWithValue(repo),
          myOrganizationsProvider.overrideWith((ref) async => [staffOrg]),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: staffOrg,
              occupancyPercent: 35,
              checkInsToday: 52,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
          orgChallengesProvider.overrideWith((ref, id) async => const []),
        ],
      );
      await tester.ensureVisible(find.text('Póster QR'));
      await tester.tap(find.text('Póster QR'));
      await tester.pumpAndSettle();
      expect(find.text('Póster QR A4 · Solar Fitness Club'), findsOneWidget);
      expect(find.textContaining('CGJOIN:GYM-SOLAR'), findsOneWidget);
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _cleanup(tester);

      // Regular MEMBER does NOT see Póster QR quick action
      final memberOrg = _sampleDash(myRole: 'MEMBER').organization;
      await _pumpViewport(
        tester,
        const ClubHubScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          organizationRepositoryProvider.overrideWithValue(repo),
          myOrganizationsProvider.overrideWith((ref) async => [memberOrg]),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: memberOrg,
              occupancyPercent: 35,
              checkInsToday: 52,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
          orgChallengesProvider.overrideWith((ref, id) async => const []),
        ],
      );
      expect(find.text('Póster QR'), findsNothing);
      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });
  });

  group('4. ClientDossierScreen AI Mesocycle Assignment & ListCardsSkeleton', () {
    testWidgets('shows ListCardsSkeleton while loading, assigns AI Mesocycle & invalidates dossier + roster',
        (tester) async {
      // 1. Loading state uses ListCardsSkeleton
      final completer = Completer<ClientDossier>();
      await _pumpViewport(
        tester,
        const ClientDossierScreen(orgId: 2, userId: 10),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          currentUserIdProvider.overrideWithValue(5),
          clientDossierProvider.overrideWith((ref, p) => completer.future),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: _sampleDash().organization,
              occupancyPercent: 35,
              checkInsToday: 52,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
        ],
      );
      expect(find.byType(ListCardsSkeleton), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _cleanup(tester);

      // 2. Loaded state: open Asignar Mesociclo IA -> call assignProgram -> invalidate dossier & show toast
      final coachRepo = _Wave4bCoachingRepo();
      var dossierFetches = 0;

      await _pumpViewport(
        tester,
        const ClientDossierScreen(orgId: 2, userId: 10),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          currentUserIdProvider.overrideWithValue(5),
          coachingRepositoryProvider.overrideWithValue(coachRepo),
          clientDossierProvider.overrideWith((ref, p) async {
            dossierFetches++;
            return _sampleDossier();
          }),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: _sampleDash().organization,
              occupancyPercent: 35,
              checkInsToday: 52,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
          coachingTemplatesProvider.overrideWith((ref, id) async => const []),
          myRoutinesProvider.overrideWith((ref) async => const []),
        ],
      );

      expect(find.text('Asignar Mesociclo IA'), findsOneWidget);
      await tester.ensureVisible(find.text('Asignar Mesociclo IA'));
      await tester.tap(find.text('Asignar Mesociclo IA'));
      await tester.pumpAndSettle();

      expect(find.text('Asignar Mesociclo IA · Sofía López'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Nombre del mesociclo (opcional)'),
        'Fuerza Competición 8S',
      );
      await tester.tap(find.widgetWithText(ChoiceChip, 'Fuerza'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, '8 semanas'));
      await tester.tap(find.widgetWithText(ChoiceChip, '8 semanas'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, '5 días/sem'));
      await tester.tap(find.widgetWithText(ChoiceChip, '5 días/sem'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(SwitchListTile));
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(TextField, 'Nota del entrenador (opcional)'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Nota del entrenador (opcional)'),
        'Mantén RPE 8 en sentadilla',
      );

      final fetchesBefore = dossierFetches;
      await tester.ensureVisible(find.text('Generar y asignar mesociclo IA'));
      await tester.tap(find.text('Generar y asignar mesociclo IA'));
      await tester.pumpAndSettle();

      expect(coachRepo.assignProgramCalls, 1);
      expect(coachRepo.lastAssignProgramArgs!['goal'], 'STRENGTH');
      expect(coachRepo.lastAssignProgramArgs!['name'], 'Fuerza Competición 8S');
      expect(coachRepo.lastAssignProgramArgs!['durationWeeks'], 8);
      expect(coachRepo.lastAssignProgramArgs!['daysPerWeek'], 5);
      expect(coachRepo.lastAssignProgramArgs!['includeDeloadWeek'], isFalse);
      expect(coachRepo.lastAssignProgramArgs!['coachNote'], 'Mantén RPE 8 en sentadilla');
      expect(find.text('Mesociclo IA asignado y enviado por chat'), findsOneWidget);
      expect(dossierFetches, greaterThan(fetchesBefore));

      // 3. 403 PLAN_UPGRADE_REQUIRED closes sheet & opens PlanUpgradeDialog cleanly
      coachRepo.failAssignWithPlanUpgrade = true;
      await tester.ensureVisible(find.text('Asignar Mesociclo IA'));
      await tester.tap(find.text('Asignar Mesociclo IA'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Generar y asignar mesociclo IA'));
      await tester.tap(find.text('Generar y asignar mesociclo IA'));
      await tester.pumpAndSettle();

      expect(find.text('Requiere Plan Pro'), findsOneWidget);
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });
  });

  group('5. Luxury Polish: ClubSkeleton & AnimatedCounter at 360x640 @ 1.25x and 1280x800', () {
    for (final vp in const [
      (name: '360x640 @ 1.25x', size: Size(360, 640), scale: 1.25),
      (name: '1280x800 @ 1.0x', size: Size(1280, 800), scale: 1.0),
    ]) {
      testWidgets('B2bDashboardScreen ClubSkeleton & AnimatedCounter Hero KPIs (${vp.name})', (tester) async {
        // Loading -> ClubSkeleton
        final dashCompleter = Completer<B2bDashboard>();
        await _pumpViewport(
          tester,
          const B2bDashboardScreen(orgId: 2),
          logicalSize: vp.size,
          textScale: vp.scale,
          disableAnimations: true,
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            b2bDashboardProvider.overrideWith((ref, id) => dashCompleter.future),
          ],
        );
        expect(find.byType(ClubSkeleton), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _cleanup(tester);

        // Loaded -> AnimatedCounter on Executive Hero MRR & KPIs
        final dash = _sampleDash(myRole: 'OWNER');
        await _pumpViewport(
          tester,
          const B2bDashboardScreen(orgId: 2),
          logicalSize: vp.size,
          textScale: vp.scale,
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            b2bDashboardProvider.overrideWith((ref, id) async => dash),
            organizationDetailProvider.overrideWith(
              (ref, id) async => OrganizationDetail(
                organization: dash.organization,
                occupancyPercent: 35,
                checkInsToday: 52,
                upcomingClasses: const [],
                announcements: const [],
                leaderboard: const [],
              ),
            ),
          ],
        );
        expect(find.byType(AnimatedCounter), findsAtLeastNWidgets(4));
        expect(find.text('6420 €'), findsOneWidget);
        expect(find.text('91%'), findsOneWidget);
        expect(find.text('84%'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _cleanup(tester);

        // Loaded COACH -> AnimatedCounter on Active Members (no MRR)
        final coachDash = _sampleDash(myRole: 'COACH');
        await _pumpViewport(
          tester,
          const B2bDashboardScreen(orgId: 2),
          logicalSize: vp.size,
          textScale: vp.scale,
          overrides: [
            currentUserIdProvider.overrideWithValue(5),
            b2bDashboardProvider.overrideWith((ref, id) async => coachDash),
            organizationDetailProvider.overrideWith(
              (ref, id) async => OrganizationDetail(
                organization: coachDash.organization,
                occupancyPercent: 35,
                checkInsToday: 52,
                upcomingClasses: const [],
                announcements: const [],
                leaderboard: const [],
              ),
            ),
          ],
        );
        expect(find.byType(AnimatedCounter), findsAtLeastNWidgets(4));
        expect(
          find.descendant(of: find.byType(AnimatedCounter), matching: find.text('104')),
          findsOneWidget,
        );
        expect(find.text('6420 €'), findsNothing);
        expect(tester.takeException(), isNull);
        await _cleanup(tester);

        // Loaded CORPORATE -> AnimatedCounter on Participation %
        final corpDash = _sampleDash(orgType: 'CORPORATE', myRole: 'OWNER');
        await _pumpViewport(
          tester,
          const B2bDashboardScreen(orgId: 2),
          logicalSize: vp.size,
          textScale: vp.scale,
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            b2bDashboardProvider.overrideWith((ref, id) async => corpDash),
            organizationDetailProvider.overrideWith(
              (ref, id) async => OrganizationDetail(
                organization: corpDash.organization,
                occupancyPercent: 35,
                checkInsToday: 52,
                upcomingClasses: const [],
                announcements: const [],
                leaderboard: const [],
              ),
            ),
          ],
        );
        expect(find.byType(AnimatedCounter), findsAtLeastNWidgets(4));
        expect(find.text('84%'), findsOneWidget);
        expect(find.text('6420 €'), findsNothing);
        expect(tester.takeException(), isNull);
        await _cleanup(tester);
      });

      testWidgets('ClubHubScreen ClubSkeleton (orgs & detail) & ROI AnimatedCounter (${vp.name})', (tester) async {
        // 1. myOrganizationsProvider loading -> ClubSkeleton
        final orgsCompleter = Completer<List<OrganizationSummary>>();
        await _pumpViewport(
          tester,
          const ClubHubScreen(),
          logicalSize: vp.size,
          textScale: vp.scale,
          disableAnimations: true,
          overrides: [
            myOrganizationsProvider.overrideWith((ref) => orgsCompleter.future),
          ],
        );
        expect(find.byType(ClubSkeleton), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _cleanup(tester);

        // 2. organizationDetailProvider loading -> ClubSkeleton inside member view
        final detailCompleter = Completer<OrganizationDetail>();
        final sampleOrg = _sampleDash().organization;
        await _pumpViewport(
          tester,
          const ClubHubScreen(),
          logicalSize: vp.size,
          textScale: vp.scale,
          disableAnimations: true,
          overrides: [
            myOrganizationsProvider.overrideWith((ref) async => [sampleOrg]),
            organizationDetailProvider.overrideWith((ref, id) => detailCompleter.future),
          ],
        );
        expect(find.byType(ClubSkeleton), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _cleanup(tester);

        // 3. Commercial Showcase Dual ROI Calculator uses AnimatedCounter on Gym & Corporate modes
        await _pumpViewport(
          tester,
          const ClubHubScreen(),
          logicalSize: vp.size,
          textScale: vp.scale,
          overrides: [
            myOrganizationsProvider.overrideWith((ref) async => const []),
            orgDirectoryProvider.overrideWith((ref) async => const []),
            clubPlansProvider.overrideWith((ref) async => const []),
          ],
        );

        await tester.scrollUntilVisible(
          find.text('INGRESOS PROTEGIDOS'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.byType(AnimatedCounter), findsNWidgets(2));
        expect(
          find.descendant(of: find.byType(AnimatedCounter), matching: find.textContaining('€/año')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: find.byType(AnimatedCounter), matching: find.textContaining('x ROI')),
          findsOneWidget,
        );

        final initialSavings = tester.widget<AnimatedCounter>(find.byType(AnimatedCounter).first).value;
        await tester.ensureVisible(find.byType(Slider).first);
        await tester.pumpAndSettle();
        final sliderBox = tester.getRect(find.byType(Slider).first);
        await tester.tapAt(Offset(sliderBox.right - 24, sliderBox.center.dy));
        await tester.pumpAndSettle();
        final updatedSavings = tester.widget<AnimatedCounter>(find.byType(AnimatedCounter).first).value;
        expect(updatedSavings, greaterThan(initialSavings));

        // Switch to Corporate HR mode -> still AnimatedCounter & zero overflow
        await tester.ensureVisible(find.text('Modo Empresa RRHH (Absentismo & Bienestar)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Modo Empresa RRHH (Absentismo & Bienestar)'));
        await tester.pumpAndSettle();

        expect(find.text('AHORRO ANUAL RRHH'), findsOneWidget);
        expect(find.byType(AnimatedCounter), findsNWidgets(2));
        expect(
          find.descendant(of: find.byType(AnimatedCounter), matching: find.textContaining('€/año')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: find.byType(AnimatedCounter), matching: find.textContaining('x ROI')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await _cleanup(tester);
      });
    }
  });

  group('6. Deep Review Adversarial Edge Cases (DST, Concurrency, Bounds, Pickers & White-Label)', () {
    test('computeRecurringClassSlots preserves exact calendar dates across DST fall-back and spring-forward', () {
      // Fall-back DST weekend in Europe/Madrid: Sunday Oct 25, 2026 (25-hour day)
      final fallSlots = computeRecurringClassSlots(
        startDate: DateTime(2026, 10, 24),
        weeks: 2,
        weekdays: const {DateTime.sunday, DateTime.monday},
        hour: 18,
        minute: 30,
      );
      expect(
        fallSlots,
        [
          DateTime(2026, 10, 25, 18, 30),
          DateTime(2026, 10, 26, 18, 30),
          DateTime(2026, 11, 1, 18, 30),
          DateTime(2026, 11, 2, 18, 30),
        ],
      );

      // Spring-forward DST weekend in Europe/Madrid: Sunday Mar 29, 2026 (23-hour day)
      final springSlots = computeRecurringClassSlots(
        startDate: DateTime(2026, 3, 28),
        weeks: 2,
        weekdays: const {DateTime.sunday, DateTime.monday},
        hour: 9,
        minute: 15,
      );
      expect(
        springSlots,
        [
          DateTime(2026, 3, 29, 9, 15),
          DateTime(2026, 3, 30, 9, 15),
          DateTime(2026, 4, 5, 9, 15),
          DateTime(2026, 4, 6, 9, 15),
        ],
      );
    });

    testWidgets('_CreateClassSheet updates preview live on HH:mm edit, validates max lengths, opens date/time pickers & inherits white-label brand',
        (tester) async {
      final repo = _Wave4bOrgRepo();
      final dash = _sampleDash(brandColor: '#FFC53D');

      await _pumpViewport(
        tester,
        const B2bDashboardScreen(orgId: 2),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          organizationRepositoryProvider.overrideWithValue(repo),
          b2bDashboardProvider.overrideWith((ref, id) async => dash),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: dash.organization,
              occupancyPercent: 35,
              checkInsToday: 52,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
        ],
      );

      await tester.tap(find.text('QR & Clases'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Programar clase'));
      await tester.pumpAndSettle();

      // White-label gold (#FFC53D) must propagate into the modal sheet Theme
      final sheetCtx = tester.element(find.text('Programar clase dirigida'));
      expect(BrandTheme.of(sheetCtx).primary, const Color(0xFFFFC53D));

      await tester.tap(find.text('Serie recurrente (2–8 sem.)'));
      await tester.pumpAndSettle();

      // Live preview must react immediately when typing a new HH:mm without any prior error
      expect(find.textContaining('Se generarán 12 clases · 4 semanas · 18:00'), findsOneWidget);
      await tester.ensureVisible(find.widgetWithText(TextField, 'Hora de inicio (HH:mm)'));
      await tester.enterText(find.widgetWithText(TextField, 'Hora de inicio (HH:mm)'), '09:45');
      await tester.pumpAndSettle();
      expect(find.textContaining('Se generarán 12 clases · 4 semanas · 09:45'), findsOneWidget);

      // Over-limit batch warning displays live before submit (7 days x 8 weeks = 56 > 40)
      for (final day in const ['M', 'J', 'S', 'D']) {
        final chip = find.widgetWithText(FilterChip, day);
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, '8 sem.'));
      await tester.tap(find.widgetWithText(ChoiceChip, '8 sem.'));
      await tester.pumpAndSettle();
      expect(find.text('Se generarían 56 sesiones (máximo 40 por lote)'), findsOneWidget);

      // Native showDatePicker & showTimePicker callbacks open & close cleanly
      await tester.ensureVisible(find.textContaining('Inicio serie:'));
      await tester.tap(find.textContaining('Inicio serie:'));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byTooltip('Elegir hora'));
      await tester.tap(find.byTooltip('Elegir hora'));
      await tester.pumpAndSettle();
      expect(find.byType(TimePickerDialog), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      // Max-length validation matching backend @Size(120/80/60)
      await tester.ensureVisible(find.widgetWithText(TextField, 'Título'));
      await tester.enterText(find.widgetWithText(TextField, 'Título'), 'T' * 121);
      await tester.enterText(find.widgetWithText(TextField, 'Entrenador'), 'C' * 81);
      await tester.enterText(find.widgetWithText(TextField, 'Sala'), 'R' * 61);
      await tester.ensureVisible(find.text('Programar serie recurrente'));
      await tester.tap(find.text('Programar serie recurrente'));
      await tester.pumpAndSettle();

      expect(find.text('Máximo 120 caracteres'), findsOneWidget);
      expect(find.text('Máximo 80 caracteres'), findsOneWidget);
      expect(find.text('Máximo 60 caracteres'), findsOneWidget);
      expect(repo.createRecurringCalls, 0);

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });

    testWidgets('_ClassAttendanceRosterSheet survives out-of-order concurrent responses, partial 403 failure & live new-booking refresh',
        (tester) async {
      final cls = _sampleClass();
      final repo = _ConcurrentAttendanceOrgRepo()
        ..rosterState = ClassRoster(
          classInfo: cls,
          confirmedCount: 3,
          attendees: const [
            ClassAttendee(userId: 101, displayName: 'Carlos Vega', username: 'carlos', status: 'CONFIRMED'),
            ClassAttendee(userId: 102, displayName: 'Lucía Sanz', username: 'lucia', status: 'CONFIRMED'),
            ClassAttendee(userId: 103, displayName: 'Mario Ruiz', username: 'mario', status: 'CONFIRMED'),
          ],
        );
      final dash = _sampleDash(brandColor: '#FFC53D');

      await _pumpViewport(
        tester,
        const B2bDashboardScreen(orgId: 2),
        logicalSize: const Size(1280, 800),
        textScale: 1.0,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          organizationRepositoryProvider.overrideWithValue(repo),
          b2bDashboardProvider.overrideWith((ref, id) async => dash),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: dash.organization,
              occupancyPercent: 35,
              checkInsToday: 52,
              upcomingClasses: [cls],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
        ],
      );

      await tester.tap(find.text('QR & Clases'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Asistencia'));
      await tester.pumpAndSettle();

      final rosterFetchesAfterOpen = repo.getRosterCalls;
      expect(find.text('0%'), findsOneWidget);

      // Fire TWO concurrent attendance mutations (Carlos 101 & Lucía 102) before either resolves
      await tester.tap(find.widgetWithText(ChoiceChip, 'Asistió').at(0));
      await tester.pump();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Asistió').at(1));
      await tester.pump();
      expect(repo.pendingCompleters.keys, containsAll([101, 102]));

      // Authoritative DB now has BOTH 101 and 102 ATTENDED
      final authoritativeBoth = ClassRoster(
        classInfo: cls,
        confirmedCount: 1,
        attendedCount: 2,
        attendees: const [
          ClassAttendee(userId: 101, displayName: 'Carlos Vega', username: 'carlos', status: 'ATTENDED'),
          ClassAttendee(userId: 102, displayName: 'Lucía Sanz', username: 'lucia', status: 'ATTENDED'),
          ClassAttendee(userId: 103, displayName: 'Mario Ruiz', username: 'mario', status: 'CONFIRMED'),
        ],
      );
      // Stale snapshot from Request 1 (processed BEFORE Lucía's request, delivered AFTER Response 2!)
      final staleFirstResponse = ClassRoster(
        classInfo: cls,
        confirmedCount: 2,
        attendedCount: 1,
        attendees: const [
          ClassAttendee(userId: 101, displayName: 'Carlos Vega', username: 'carlos', status: 'ATTENDED'),
          ClassAttendee(userId: 102, displayName: 'Lucía Sanz', username: 'lucia', status: 'CONFIRMED'),
          ClassAttendee(userId: 103, displayName: 'Mario Ruiz', username: 'mario', status: 'CONFIRMED'),
        ],
      );
      repo.rosterState = authoritativeBoth;

      // Resolve Request 2 (Lucía) FIRST, then stale Request 1 (Carlos) SECOND!
      repo.pendingCompleters[102]!.complete(authoritativeBoth);
      await tester.pump();
      repo.pendingCompleters[101]!.complete(staleFirstResponse);
      await tester.pumpAndSettle();

      // Both Carlos & Lucía MUST remain ATTENDED (67%) and refresh coalesced to 1 fetch
      expect(find.text('67%'), findsOneWidget);
      expect(find.text('Presente'), findsNWidgets(2));
      expect(repo.getRosterCalls, rosterFetchesAfterOpen + 1);

      // Partial concurrent failure + live new attendee from server refresh:
      // Carlos (101) -> Ausente (FAILS 403), Mario (103) -> Asistió (SUCCEEDS), and server adds Sofía (105)
      repo.pendingCompleters.clear();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Ausente').at(0)); // Carlos 101
      await tester.pump();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Asistió').at(2)); // Mario 103
      await tester.pump();

      final rosterWithNewBooking = ClassRoster(
        classInfo: cls,
        confirmedCount: 1,
        attendedCount: 3,
        attendees: const [
          ClassAttendee(userId: 101, displayName: 'Carlos Vega', username: 'carlos', status: 'ATTENDED'),
          ClassAttendee(userId: 102, displayName: 'Lucía Sanz', username: 'lucia', status: 'ATTENDED'),
          ClassAttendee(userId: 103, displayName: 'Mario Ruiz', username: 'mario', status: 'ATTENDED'),
          ClassAttendee(userId: 105, displayName: 'Sofía Nueva', username: 'sofia_new', status: 'CONFIRMED'),
        ],
      );
      repo.rosterState = rosterWithNewBooking;

      repo.pendingCompleters[103]!.complete(rosterWithNewBooking);
      await tester.pump();
      repo.pendingCompleters[101]!.completeError(
        _dioError(403, {'error': 'Permiso revocado temporalmente.'}),
      );
      await tester.pumpAndSettle();

      // Carlos reverted to Presente, Mario succeeded, error banner shown, AND Sofía Nueva appeared!
      expect(find.text('Permiso revocado temporalmente.'), findsOneWidget);
      expect(find.text('Sofía Nueva'), findsOneWidget);
      expect(find.text('Presente'), findsNWidgets(3));
      expect(find.text('75%'), findsOneWidget); // 3 of 4 attended

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });

    testWidgets('ClientDossierScreen _AssignProgramSheet enforces 120/300 bounds, recovers from 500, invalidates coachingRosterProvider & inherits brand',
        (tester) async {
      final coachRepo = _Wave4bCoachingRepo()..failAssignWithServerError = true;
      final dash = _sampleDash(brandColor: '#FFC53D');
      var dossierFetches = 0;
      var rosterFetches = 0;
      const rosterParams = (orgId: 2, coachUserId: null, filter: null, search: null);

      await _pumpViewport(
        tester,
        Consumer(
          builder: (context, ref, _) {
            // Keep coachingRosterProvider active so we verify invalidation triggers refetch
            ref.watch(coachingRosterProvider(rosterParams));
            return const ClientDossierScreen(orgId: 2, userId: 10);
          },
        ),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          currentUserIdProvider.overrideWithValue(5),
          coachingRepositoryProvider.overrideWithValue(coachRepo),
          clientDossierProvider.overrideWith((ref, p) async {
            dossierFetches++;
            return _sampleDossier();
          }),
          coachingRosterProvider.overrideWith((ref, p) async {
            rosterFetches++;
            return const CoachingRoster(organizationId: 2, coaches: [], clients: []);
          }),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: dash.organization,
              occupancyPercent: 35,
              checkInsToday: 52,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
          coachingTemplatesProvider.overrideWith((ref, id) async => const []),
          myRoutinesProvider.overrideWith((ref) => Completer<List<Routine>>().future),
        ],
      );

      // Verify _DossierAssignRoutineSheet uses ListCardsSkeleton while routines are loading
      await tester.ensureVisible(find.text('Asignar rutina'));
      await tester.tap(find.text('Asignar rutina'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(ListCardsSkeleton), findsOneWidget);
      Navigator.of(tester.element(find.byType(ListCardsSkeleton))).pop();
      await tester.pumpAndSettle();

      // Open _AssignProgramSheet and verify white-label brand propagation
      await tester.ensureVisible(find.text('Asignar Mesociclo IA'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Asignar Mesociclo IA'));
      await tester.pumpAndSettle();

      final sheetCtx = tester.element(find.text('Asignar Mesociclo IA · Sofía López'));
      expect(BrandTheme.of(sheetCtx).primary, const Color(0xFFFFC53D));

      // Over-limit name (>120) and coachNote (>300) block submission cleanly
      await tester.enterText(
        find.widgetWithText(TextField, 'Nombre del mesociclo (opcional)'),
        'A' * 121,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(TextField, 'Nota del entrenador (opcional)'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Nota del entrenador (opcional)'),
        'N' * 301,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Generar y asignar mesociclo IA'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Generar y asignar mesociclo IA'));
      await tester.pumpAndSettle();

      expect(find.text('Máximo 120 caracteres'), findsOneWidget);
      expect(find.text('Máximo 300 caracteres'), findsOneWidget);
      expect(coachRepo.assignProgramCalls, 0);

      // Fix lengths -> HTTP 500 keeps sheet open with inline error & preserved values
      await tester.ensureVisible(find.widgetWithText(TextField, 'Nombre del mesociclo (opcional)'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Nombre del mesociclo (opcional)'),
        'Mesociclo Híbrido 12S',
      );
      await tester.ensureVisible(find.widgetWithText(TextField, 'Nota del entrenador (opcional)'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Nota del entrenador (opcional)'),
        'Foco en control excéntrico',
      );
      await tester.ensureVisible(find.text('Generar y asignar mesociclo IA'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Generar y asignar mesociclo IA'));
      await tester.pumpAndSettle();

      expect(coachRepo.assignProgramCalls, 1);
      expect(find.text('Error temporal generando el mesociclo IA.'), findsOneWidget);
      expect(find.text('Mesociclo Híbrido 12S'), findsOneWidget);

      // Retry after transient 500 -> succeeds and invalidates BOTH dossier AND coachingRosterProvider
      coachRepo.failAssignWithServerError = false;
      final dossierBefore = dossierFetches;
      final rosterBefore = rosterFetches;
      await tester.ensureVisible(find.text('Generar y asignar mesociclo IA'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Generar y asignar mesociclo IA'));
      await tester.pumpAndSettle();

      expect(coachRepo.assignProgramCalls, 2);
      expect(find.text('Mesociclo IA asignado y enviado por chat'), findsOneWidget);
      expect(dossierFetches, greaterThan(dossierBefore));
      expect(rosterFetches, greaterThan(rosterBefore));

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });

    testWidgets('ClubHubScreen Póster QR chip surfaces 403 error snackbar cleanly', (tester) async {
      final repo = _Wave4bOrgRepo()..failQrPosterWith403 = true;
      final staffOrg = _sampleDash(myRole: 'COACH').organization;

      await _pumpViewport(
        tester,
        const ClubHubScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          organizationRepositoryProvider.overrideWithValue(repo),
          myOrganizationsProvider.overrideWith((ref) async => [staffOrg]),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: staffOrg,
              occupancyPercent: 35,
              checkInsToday: 52,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
          orgChallengesProvider.overrideWith((ref, id) async => const []),
        ],
      );

      await tester.ensureVisible(find.text('Póster QR'));
      await tester.tap(find.text('Póster QR'));
      await tester.pumpAndSettle();

      expect(repo.exportQrPosterCalls, 1);
      expect(find.text('Tu membresía de personal no está activa.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });
  });
}
