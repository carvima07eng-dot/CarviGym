import 'dart:async';
import 'dart:io';

import 'package:carvigym/config/theme.dart';
import 'package:carvigym/features/anatomy3d/anatomy3d.dart';
import 'package:carvigym/models/body_measurement.dart';
import 'package:carvigym/models/boss.dart';
import 'package:carvigym/models/chat.dart';
import 'package:carvigym/models/coaching.dart';
import 'package:carvigym/models/exercise.dart';
import 'package:carvigym/models/gamification.dart';
import 'package:carvigym/models/organization.dart';
import 'package:carvigym/models/program.dart';
import 'package:carvigym/models/progress.dart';
import 'package:carvigym/models/ranking.dart';
import 'package:carvigym/models/recovery.dart';
import 'package:carvigym/models/routine.dart';
import 'package:carvigym/models/social.dart';
import 'package:carvigym/models/stats.dart';
import 'package:carvigym/models/user.dart';
import 'package:carvigym/models/wellness.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/providers/boss_provider.dart';
import 'package:carvigym/providers/chat_provider.dart';
import 'package:carvigym/providers/coaching_provider.dart';
import 'package:carvigym/providers/exercise_provider.dart';
import 'package:carvigym/providers/gamification_provider.dart';
import 'package:carvigym/providers/organization_provider.dart';
import 'package:carvigym/providers/program_provider.dart';
import 'package:carvigym/providers/progress_provider.dart';
import 'package:carvigym/providers/ranking_provider.dart';
import 'package:carvigym/providers/routine_provider.dart';
import 'package:carvigym/providers/social_provider.dart';
import 'package:carvigym/providers/stats_provider.dart';
import 'package:carvigym/providers/user_provider.dart';
import 'package:carvigym/providers/wellness_provider.dart';
import 'package:carvigym/providers/workout_provider.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/coaching_repository.dart';
import 'package:carvigym/repositories/organization_repository.dart';
import 'package:carvigym/repositories/program_repository.dart';
import 'package:carvigym/repositories/social_repository.dart';
import 'package:carvigym/repositories/wellness_repository.dart';
import 'package:carvigym/screens/anatomy/anatomy_studio_screen.dart';
import 'package:carvigym/screens/club/b2b_dashboard_screen.dart';
import 'package:carvigym/screens/club/client_dossier_screen.dart';
import 'package:carvigym/screens/club/club_hub_screen.dart';
import 'package:carvigym/screens/club/reception_kiosk_screen.dart';
import 'package:carvigym/screens/home/dashboard_screen.dart';
import 'package:carvigym/screens/program/mesocycle_planner_screen.dart';
import 'package:carvigym/screens/stats/stats_screen.dart';
import 'package:carvigym/screens/wellness/wellness_screen.dart';
import 'package:carvigym/services/websocket_service.dart';
import 'package:carvigym/widgets/social/comments_sheet.dart';
import 'package:carvigym/widgets/ui/ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart' hide Badge;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:timeago/timeago.dart' as timeago;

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

class _TestWsService extends WebSocketService {
  _TestWsService(super.ref) : super(isTestEnv: true);

  @override
  VoidCallback subscribe(
    String destination,
    TopicMessageCallback callback, {
    Map<String, String>? headers,
  }) =>
      () {};
}

class _IdleWorkoutNotifier extends ActiveWorkoutNotifier {
  _IdleWorkoutNotifier(super.ref) : super(loggedIn: false) {
    state = const AsyncValue.data(null);
  }
}

Future<ProviderContainer> _pumpScreen(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(390, 844),
  double textScale = 1.0,
  bool disableAnimations = true,
  BrandTheme? brand,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = Size(size.width * 2, size.height * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);

  final container = ProviderContainer(overrides: overrides);
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.buildDarkTheme(brand: brand),
        builder: (context, w) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: w!,
        ),
        home: child,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return container;
}

Future<void> _unmountScreen(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  final scrollable = find.byType(Scrollable).first;
  await tester.scrollUntilVisible(target, 220, scrollable: scrollable);
  await tester.pump();
}

// ---------------------------------------------------------------------------
// Spy Repositories & Builders

class _SpySocialRepository extends SocialRepository {
  final Map<int, PagedResponse<Comment>> pages;
  final Comment nextCreated;
  final Map<int, Completer<void>> pageGates;
  int getCommentsPagedCalls = 0;
  final List<int> requestedPages = [];
  int addCommentCalls = 0;
  final List<int> deletedCommentIds = [];

  _SpySocialRepository({
    required this.pages,
    required this.nextCreated,
    this.pageGates = const {},
  }) : super(Dio());

  @override
  Future<PagedResponse<Comment>> getCommentsPaged(
    int postId, {
    int page = 0,
    int size = 20,
  }) async {
    getCommentsPagedCalls++;
    requestedPages.add(page);
    final gate = pageGates[page];
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    return pages[page] ??
        PagedResponse<Comment>(
          content: const [],
          page: page,
          size: size,
          totalElements: 0,
          totalPages: 0,
          last: true,
        );
  }

  @override
  Future<Comment> addComment(int postId, String content) async {
    addCommentCalls++;
    return Comment(
      id: nextCreated.id,
      authorId: nextCreated.authorId,
      authorUsername: nextCreated.authorUsername,
      authorDisplayName: nextCreated.authorDisplayName,
      content: content,
      createdAt: nextCreated.createdAt,
    );
  }

  @override
  Future<void> deleteComment(int commentId) async {
    deletedCommentIds.add(commentId);
  }
}

class _SpyWellnessRepository extends WellnessRepository {
  final WellnessOverview overview;
  final BodyMeasurementOverview measurements;

  int getTodayCalls = 0;
  String? lastRequestedDate;
  int updateMetricsCalls = 0;
  double? lastMetricsWeightKg;
  int upsertMeasurementCalls = 0;
  String? lastMeasuredOn;
  String? lastMeasurementNotes;
  bool notesPassedToUpsert = false;
  double? lastWeightKg;
  double? lastBodyFatPct;
  double? lastShouldersCm;
  double? lastLeftThighCm;
  double? lastLeftCalfCm;
  double? lastNeckCm;

  _SpyWellnessRepository({
    required this.overview,
    required this.measurements,
  }) : super(Dio());

  @override
  Future<WellnessOverview> getToday({String? date}) async {
    getTodayCalls++;
    lastRequestedDate = date;
    return overview;
  }

  @override
  Future<WellnessOverview> updateMetrics({
    String? date,
    int? waterMl,
    int? addWaterMl,
    int? waterTargetMl,
    int? caloriesTarget,
    int? proteinTargetG,
    int? carbsTargetG,
    int? fatTargetG,
    double? sleepHours,
    int? energyLevel,
    int? stressLevel,
    int? sorenessLevel,
    double? bodyWeightKg,
    int? steps,
    String? notes,
  }) async {
    updateMetricsCalls++;
    lastMetricsWeightKg = bodyWeightKg;
    return overview;
  }

  @override
  Future<BodyMeasurementOverview> upsertMeasurement({
    String? measuredOn,
    double? weightKg,
    double? bodyFatPct,
    double? neckCm,
    double? shouldersCm,
    double? chestCm,
    double? waistCm,
    double? hipsCm,
    double? leftBicepCm,
    double? rightBicepCm,
    double? leftThighCm,
    double? rightThighCm,
    double? leftCalfCm,
    double? rightCalfCm,
    String? notes,
  }) async {
    upsertMeasurementCalls++;
    lastMeasuredOn = measuredOn;
    lastMeasurementNotes = notes;
    notesPassedToUpsert = notes != null;
    lastWeightKg = weightKg;
    lastBodyFatPct = bodyFatPct;
    lastShouldersCm = shouldersCm;
    lastLeftThighCm = leftThighCm;
    lastLeftCalfCm = leftCalfCm;
    lastNeckCm = neckCm;
    return measurements;
  }
}

class _SpyProgramRepository extends ProgramRepository {
  final TrainingProgram program;
  int generateCalls = 0;
  int completeDayCalls = 0;
  int deleteCalls = 0;

  _SpyProgramRepository(this.program) : super(Dio());

  @override
  Future<TrainingProgram> generateProgram({
    required String goal,
    String? name,
    String? description,
    int durationWeeks = 6,
    int daysPerWeek = 4,
    String? experienceLevel,
    bool includeDeloadWeek = true,
    String? coachNote,
  }) async {
    generateCalls++;
    return program;
  }

  @override
  Future<TrainingProgram> completeDay(
    int programId,
    int dayId, {
    int? workoutId,
  }) async {
    completeDayCalls++;
    return TrainingProgram(
      id: program.id,
      name: program.name,
      goal: program.goal,
      durationWeeks: program.durationWeeks,
      daysPerWeek: program.daysPerWeek,
      currentWeek: program.currentWeek,
      completedDays: program.completedDays + 1,
      totalDays: program.totalDays,
      xpAwarded: 30,
    );
  }

  @override
  Future<void> deleteProgram(int id) async {
    deleteCalls++;
  }
}

class _SpyCoachingRepository extends CoachingRepository {
  final TrainingProgram assignedProgram;
  int assignProgramCalls = 0;

  _SpyCoachingRepository(this.assignedProgram) : super(Dio());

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
    return assignedProgram;
  }
}

class _SpyOrganizationRepository extends OrganizationRepository {
  GymClassItem? nextBookReturn;
  CheckInResult? nextCheckInResult;
  int bookCalls = 0;
  int cancelCalls = 0;

  _SpyOrganizationRepository() : super(Dio());

  @override
  Future<GymClassItem> bookClass(int orgId, int classId) async {
    bookCalls++;
    return nextBookReturn!;
  }

  @override
  Future<GymClassItem> cancelBooking(int orgId, int classId) async {
    cancelCalls++;
    return nextBookReturn!;
  }

  @override
  Future<CheckInResult> checkIn(
    int orgId, {
    String? passCode,
    int? memberUserId,
    String? method,
  }) async =>
      nextCheckInResult!;
}

OrganizationSummary _org({
  int id = 10,
  String? myRole = 'OWNER',
  String? myMembershipStatus = 'ACTIVE',
  String orgType = 'GYM',
  String brandColor = '#FF8A00',
  String secondaryColor = '#22D39B',
}) =>
    OrganizationSummary(
      id: id,
      name: 'Titan Club Pro',
      slug: 'titan-club-pro',
      orgType: orgType,
      inviteCode: 'TITAN10',
      brandColor: brandColor,
      secondaryColor: secondaryColor,
      myRole: myRole,
      myMembershipStatus: myMembershipStatus,
      maxCapacity: 80,
      currentOccupancy: 24,
      memberCount: 120,
      myQrPayload: 'CGPASS:10:ABC',
    );

GymClassItem _gymClass({
  required int id,
  required String title,
  String? myBookingStatus,
  bool full = false,
}) =>
    GymClassItem(
      id: id,
      title: title,
      category: 'STRENGTH',
      coachName: 'Coach Laura',
      room: 'Sala A',
      startTime: DateTime(2026, 12, 6, 18, 0),
      durationMinutes: 50,
      capacity: 20,
      confirmedCount: full ? 20 : 12,
      waitlistCount: 0,
      myBookingStatus: myBookingStatus,
      full: full,
    );

DailyWellness _dailyWellness({String date = '2026-12-05'}) => DailyWellness(
      date: date,
      caloriesConsumed: 1850,
      caloriesTarget: 2400,
      proteinG: 130,
      proteinTargetG: 165,
      carbsG: 200,
      carbsTargetG: 260,
      fatG: 52,
      fatTargetG: 70,
      waterMl: 1500,
      waterTargetMl: 2800,
      sleepHours: 7.5,
      energyLevel: 4,
      stressLevel: 2,
      steps: 6400,
      readinessScore: 84,
      readinessLabel: 'Listo para rendir',
    );

WellnessOverview _wellnessOverview() {
  final today = _dailyWellness();
  return WellnessOverview(
    today: today,
    meals: const [],
    recentDays: [today],
    coachInsight: 'Buena recuperación hoy.',
  );
}

TrainingProgram _sampleProgram({int id = 42}) {
  final day1 = ProgramDay(
    id: 101,
    weekNumber: 1,
    dayNumber: 1,
    title: 'Empuje Fuerza',
    focusMuscles: 'CHEST,SHOULDERS',
    intensityRpeTarget: 8.0,
    volumeMultiplier: 1.0,
    completed: false,
  );
  return TrainingProgram(
    id: id,
    userId: 1,
    name: 'Hipertrofia Bloque A',
    goal: 'HYPERTROPHY',
    durationWeeks: 6,
    daysPerWeek: 4,
    currentWeek: 1,
    deloadWeek: 6,
    active: true,
    completedDays: 2,
    totalDays: 24,
    adherencePct: 50,
    nextDay: day1,
    weeks: [
      ProgramWeek(
        weekNumber: 1,
        intensityRpeTarget: 8.0,
        volumeMultiplier: 1.0,
        completedDays: 0,
        totalDays: 1,
        completed: false,
        days: [day1],
      ),
    ],
    days: [day1],
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadFonts();
    await initializeDateFormatting('es', null);
    timeago.setLocaleMessages('es', timeago.EsMessages());
  });

  group('Model QA Fixes (H4 + M11)', () {
    test('GymClassItem exposes isAttended, isNoShow, and isAttendanceFinalized accurately', () {
      final attended = _gymClass(id: 1, title: 'HIIT', myBookingStatus: 'ATTENDED');
      expect(attended.isAttended, isTrue);
      expect(attended.isNoShow, isFalse);
      expect(attended.isAttendanceFinalized, isTrue);
      expect(attended.isBooked, isFalse);

      final noShow = _gymClass(id: 2, title: 'Yoga', myBookingStatus: 'NO_SHOW');
      expect(noShow.isAttended, isFalse);
      expect(noShow.isNoShow, isTrue);
      expect(noShow.isAttendanceFinalized, isTrue);
      expect(noShow.isBooked, isFalse);

      final confirmed = _gymClass(id: 3, title: 'Fuerza', myBookingStatus: 'CONFIRMED');
      expect(confirmed.isAttended, isFalse);
      expect(confirmed.isNoShow, isFalse);
      expect(confirmed.isAttendanceFinalized, isFalse);
      expect(confirmed.isBooked, isTrue);

      final waitlisted = _gymClass(id: 4, title: 'Spinning', myBookingStatus: 'WAITLISTED');
      expect(waitlisted.isAttendanceFinalized, isFalse);
      expect(waitlisted.isBooked, isTrue);

      final open = _gymClass(id: 5, title: 'Movilidad', myBookingStatus: null);
      expect(open.isAttendanceFinalized, isFalse);
      expect(open.isBooked, isFalse);
    });

    test('OrganizationSummary.isOperationalStaff requires staff role AND ACTIVE membership', () {
      expect(_org(myRole: 'OWNER', myMembershipStatus: 'ACTIVE').isOperationalStaff, isTrue);
      expect(_org(myRole: 'ADMIN', myMembershipStatus: 'ACTIVE').isOperationalStaff, isTrue);
      expect(_org(myRole: 'COACH', myMembershipStatus: 'ACTIVE').isOperationalStaff, isTrue);

      // Non-ACTIVE staff memberships must be blocked from operational controls
      for (final status in const ['TRIAL', 'PAUSED', 'EXPIRED', 'PENDING', 'LEFT', null]) {
        expect(
          _org(myRole: 'OWNER', myMembershipStatus: status).isOperationalStaff,
          isFalse,
          reason: 'OWNER with status=$status must not be operational staff',
        );
        expect(
          _org(myRole: 'ADMIN', myMembershipStatus: status).isOperationalStaff,
          isFalse,
          reason: 'ADMIN with status=$status must not be operational staff',
        );
        expect(
          _org(myRole: 'COACH', myMembershipStatus: status).isOperationalStaff,
          isFalse,
          reason: 'COACH with status=$status must not be operational staff',
        );
      }

      // Active non-staff members are never operational staff
      expect(_org(myRole: 'MEMBER', myMembershipStatus: 'ACTIVE').isOperationalStaff, isFalse);
      expect(_org(myRole: null, myMembershipStatus: 'ACTIVE').isOperationalStaff, isFalse);
    });
  });

  group('ClubHubScreen (H4 + M11 + Luxury Polish)', () {
    testWidgets('renders ATTENDED & NO_SHOW chips, hides Reservar plaza on finalized classes, and handles zero overflow', (tester) async {
      final org = _org(myRole: 'OWNER', myMembershipStatus: 'ACTIVE');
      final detail = OrganizationDetail(
        organization: org,
        occupancyPercent: 30,
        checkInsToday: 18,
        upcomingClasses: [
          _gymClass(id: 1, title: 'Metcon Mañana', myBookingStatus: 'ATTENDED'),
          _gymClass(id: 2, title: 'CrossFit Tarde', myBookingStatus: 'NO_SHOW'),
          _gymClass(id: 3, title: 'Movilidad Noche', myBookingStatus: null),
        ],
        announcements: const [],
        leaderboard: const [],
        myCoachingPlan: MyCoachingPlan(
          organizationId: org.id,
          coachUserId: 9,
          coachName: 'Coach Elena',
          assignedRoutines: [
            AssignedRoutineAdherence(
              routine: Routine(
                id: 50,
                creatorId: 9,
                creatorUsername: 'elena',
                name: 'Fuerza Club',
              ),
              targetDaysPerWeek: 4,
              completedThisWeek: 3,
              completedLast30d: 12,
              weeklyAdherencePct: 75,
            ),
          ],
        ),
      );

      await _pumpScreen(
        tester,
        const ClubHubScreen(),
        size: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          myOrganizationsProvider.overrideWith((ref) async => [org]),
          organizationDetailProvider(org.id).overrideWith((ref) async => detail),
          orgChallengesProvider(org.id).overrideWith((ref) async => const []),
        ],
      );

      // ACTIVE OWNER sees operational staff controls
      expect(find.text('Abrir Panel B2B Dirección & Coaches'), findsOneWidget);
      expect(find.text('Quiosco Recepción'), findsOneWidget);
      expect(find.text('TV Wallboard'), findsOneWidget);
      expect(find.text('Póster QR'), findsOneWidget);

      // Deterministic routine bar upgraded to AnimatedProgressBar
      expect(find.byType(AnimatedProgressBar), findsWidgets);
      expect(find.byType(LinearProgressIndicator), findsNothing);

      // Styled RefreshIndicator
      final refresh = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator));
      expect(refresh.backgroundColor, AppTheme.card);

      // Scroll to classes and verify ATTENDED / NO_SHOW chips & CTA visibility
      await _scrollTo(tester, find.text('Asistencia confirmada'));
      expect(find.text('Asistencia confirmada'), findsOneWidget);
      await _scrollTo(tester, find.text('Falta registrada'));
      expect(find.text('Falta registrada'), findsOneWidget);

      // Only the 1 open class ('Movilidad Noche') shows 'Reservar plaza'; finalized classes do not!
      await _scrollTo(tester, find.text('Movilidad Noche'));
      expect(find.text('Reservar plaza'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('hides B2B/Kiosk/Wallboard/QR Poster controls for TRIAL/PAUSED/EXPIRED staff', (tester) async {
      for (final status in const ['TRIAL', 'PAUSED', 'EXPIRED', 'PENDING']) {
        final org = _org(id: 20, myRole: 'OWNER', myMembershipStatus: status);
        final detail = OrganizationDetail(
          organization: org,
          occupancyPercent: 20,
          checkInsToday: 5,
          upcomingClasses: const [],
          announcements: const [],
          leaderboard: const [],
        );
        await _pumpScreen(
          tester,
          const ClubHubScreen(),
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            myOrganizationsProvider.overrideWith((ref) async => [org]),
            organizationDetailProvider(org.id).overrideWith((ref) async => detail),
            orgChallengesProvider(org.id).overrideWith((ref) async => const []),
          ],
        );
        expect(
          find.text('Abrir Panel B2B Dirección & Coaches'),
          findsNothing,
          reason: 'Staff with $status status must not see Panel B2B CTA',
        );
        expect(find.text('Quiosco Recepción'), findsNothing);
        expect(find.text('TV Wallboard'), findsNothing);
        expect(find.text('Póster QR'), findsNothing);
        await _unmountScreen(tester);
      }
    });

    testWidgets('_toggleBooking never shows "Reserva cancelada" if API returns ATTENDED or NO_SHOW', (tester) async {
      final org = _org(myRole: 'MEMBER', myMembershipStatus: 'ACTIVE');
      final staleClass = _gymClass(id: 7, title: 'Boxeo Técnico', myBookingStatus: null);
      final spyRepo = _SpyOrganizationRepository()
        ..nextBookReturn = _gymClass(id: 7, title: 'Boxeo Técnico', myBookingStatus: 'ATTENDED');
      final detail = OrganizationDetail(
        organization: org,
        occupancyPercent: 25,
        checkInsToday: 8,
        upcomingClasses: [staleClass],
        announcements: const [],
        leaderboard: const [],
      );

      await _pumpScreen(
        tester,
        const ClubHubScreen(),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          organizationRepositoryProvider.overrideWithValue(spyRepo),
          myOrganizationsProvider.overrideWith((ref) async => [org]),
          organizationDetailProvider(org.id).overrideWith((ref) async => detail),
          orgChallengesProvider(org.id).overrideWith((ref) async => const []),
        ],
      );

      await _scrollTo(tester, find.text('Reservar plaza'));
      await tester.tap(find.text('Reservar plaza'));
      await tester.pumpAndSettle();

      expect(spyRepo.bookCalls, 1);
      expect(find.text('Asistencia confirmada en Boxeo Técnico'), findsOneWidget);
      expect(find.text('Reserva cancelada'), findsNothing);
    });
  });

  group('WellnessScreen (H1 + H2 + M3 + M4 + M5 + Luxury Polish)', () {
    testWidgets('H1: displays newest 5 measurements first when 7 chronological ASC items exist', (tester) async {
      // Chronological ASC (oldest first: Jan 1 .. Jan 7)
      final historyAsc = List.generate(
        7,
        (i) => BodyMeasurement(
          id: i + 1,
          measuredOn: '2026-01-0${i + 1}',
          weightKg: 70.0 + i,
        ),
      );
      final bmOverview = BodyMeasurementOverview(
        latest: historyAsc.last,
        baseline: historyAsc.first,
        history: historyAsc,
      );
      final customBrand = BrandTheme.fromColors(
        primary: const Color(0xFFFF6B00),
        secondary: const Color(0xFF00E5A0),
        isWhiteLabeled: true,
      );

      await _pumpScreen(
        tester,
        const WellnessScreen(),
        brand: customBrand,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          wellnessOverviewProvider.overrideWith((ref) async => _wellnessOverview()),
          bodyMeasurementsProvider.overrideWith((ref) async => bmOverview),
          myOrganizationsProvider.overrideWith((ref) async => const []),
        ],
      );

      // Zero raw LinearProgressIndicator; AnimatedProgressBar used for steps, hydration & macros
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(AnimatedProgressBar), findsWidgets);

      await _scrollTo(tester, find.text('MEDICIONES RECIENTES'));
      await _scrollTo(tester, find.text('Ver todas (7)'));

      // Newest 5 (76.0, 75.0, 74.0, 73.0, 72.0 kg) are visible; oldest 2 (70.0, 71.0 kg) are hidden initially
      expect(find.text('76.0 kg'), findsOneWidget);
      expect(find.text('72.0 kg'), findsOneWidget);
      expect(find.text('71.0 kg'), findsNothing);
      expect(find.text('70.0 kg'), findsNothing);

      // Verify newest-first vertical order: 76.0 kg sits above 72.0 kg
      expect(
        tester.getTopLeft(find.text('76.0 kg')).dy,
        lessThan(tester.getTopLeft(find.text('72.0 kg')).dy),
      );

      // Expand to verify oldest entries appear below
      await tester.tap(find.text('Ver todas (7)'));
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.text('70.0 kg'));
      expect(find.text('70.0 kg'), findsOneWidget);
      expect(find.text('71.0 kg'), findsOneWidget);
    });

    testWidgets('H2 + M5: validates backend-aligned bounds, sends explicit measuredOn, and clears notes with empty string', (tester) async {
      final initialMeasurement = BodyMeasurement(
        id: 1,
        measuredOn: '2026-12-05',
        weightKg: 78.0,
        notes: 'Nota previa en ayunas',
      );
      final bmOverview = BodyMeasurementOverview(
        latest: initialMeasurement,
        baseline: initialMeasurement,
        history: [initialMeasurement],
      );
      final spyRepo = _SpyWellnessRepository(
        overview: _wellnessOverview(),
        measurements: bmOverview,
      );

      await _pumpScreen(
        tester,
        const WellnessScreen(),
        size: const Size(430, 900),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          wellnessRepositoryProvider.overrideWithValue(spyRepo),
          wellnessOverviewProvider.overrideWith((ref) async => _wellnessOverview()),
          bodyMeasurementsProvider.overrideWith((ref) async => bmOverview),
          myOrganizationsProvider.overrideWith((ref) async => const []),
        ],
      );

      await _scrollTo(tester, find.byKey(const Key('wellness_add_measurement_btn')));
      await tester.tap(find.byKey(const Key('wellness_add_measurement_btn')));
      await tester.pumpAndSettle();

      // Out-of-bounds values must trigger backend-aligned validation messages
      await tester.enterText(find.widgetWithText(TextField, 'Peso (kg)'), '24');
      await tester.enterText(find.widgetWithText(TextField, '% Grasa'), '71');
      await tester.enterText(find.widgetWithText(TextField, 'Hombros (cm)'), '59');
      await tester.enterText(find.widgetWithText(TextField, 'Muslo Izq. (cm)'), '29');
      await tester.enterText(find.widgetWithText(TextField, 'Gemelo Izq. (cm)'), '19');
      await tester.enterText(find.widgetWithText(TextField, 'Cuello (cm)'), '81');
      await tester.tap(find.byKey(const Key('save_body_measurement_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Entre 25 y 350 kg'), findsOneWidget);
      expect(find.text('Entre 2 y 70 %'), findsOneWidget);
      expect(find.text('Entre 60 y 200 cm'), findsOneWidget);
      expect(find.text('Entre 30 y 120 cm'), findsOneWidget);
      expect(find.text('Entre 20 y 80 cm'), findsNWidgets(2)); // calf + neck
      expect(spyRepo.upsertMeasurementCalls, 0);

      // Valid boundary values matching UpsertBodyMeasurementRequest + cleared notes
      await tester.enterText(find.widgetWithText(TextField, 'Peso (kg)'), '25');
      await tester.enterText(find.widgetWithText(TextField, '% Grasa'), '70');
      await tester.enterText(find.widgetWithText(TextField, 'Hombros (cm)'), '60');
      await tester.enterText(find.widgetWithText(TextField, 'Muslo Izq. (cm)'), '120');
      await tester.enterText(find.widgetWithText(TextField, 'Gemelo Izq. (cm)'), '80');
      await tester.enterText(find.widgetWithText(TextField, 'Cuello (cm)'), '80');
      await tester.enterText(find.widgetWithText(TextField, 'Notas (opcional)'), '');
      await tester.tap(find.byKey(const Key('save_body_measurement_btn')));
      await tester.pumpAndSettle();

      expect(spyRepo.upsertMeasurementCalls, 1);
      expect(spyRepo.lastWeightKg, 25.0);
      expect(spyRepo.lastBodyFatPct, 70.0);
      expect(spyRepo.lastShouldersCm, 60.0);
      expect(spyRepo.lastLeftThighCm, 120.0);
      expect(spyRepo.lastLeftCalfCm, 80.0);
      expect(spyRepo.lastNeckCm, 80.0);
      // M5: explicit local ISO date passed even for today (never null)
      expect(spyRepo.lastMeasuredOn, matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
      // M5: clearing existing notes sends '' instead of null so backend clears it
      expect(spyRepo.notesPassedToUpsert, isTrue);
      expect(spyRepo.lastMeasurementNotes, '');
    });

    testWidgets('M3 + M4: guards _wellnessByDateProvider on null uid and invalidates dependent providers on mutation', (tester) async {
      final spyRepo = _SpyWellnessRepository(
        overview: _wellnessOverview(),
        measurements: const BodyMeasurementOverview(),
      );

      // M3: when currentUserIdProvider is null, switching day must NOT call getToday
      await _pumpScreen(
        tester,
        const WellnessScreen(),
        overrides: [
          currentUserIdProvider.overrideWithValue(null),
          wellnessRepositoryProvider.overrideWithValue(spyRepo),
          wellnessOverviewProvider.overrideWith((ref) async => _wellnessOverview()),
          bodyMeasurementsProvider.overrideWith((ref) async => const BodyMeasurementOverview()),
          myOrganizationsProvider.overrideWith((ref) async => const []),
        ],
      );
      await tester.tap(find.byTooltip('Día anterior'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(spyRepo.getTodayCalls, 0);
      await _unmountScreen(tester);

      // M4: mutating wellness invalidates strengthStandards, trainingHeatmap, progress, league & streak
      var standardsReads = 0;
      var heatmapReads = 0;
      var progressReads = 0;
      var leagueReads = 0;
      var streakReads = 0;

      final container = await _pumpScreen(
        tester,
        const WellnessScreen(),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          wellnessRepositoryProvider.overrideWithValue(spyRepo),
          wellnessOverviewProvider.overrideWith((ref) async => _wellnessOverview()),
          bodyMeasurementsProvider.overrideWith((ref) async => const BodyMeasurementOverview()),
          myOrganizationsProvider.overrideWith((ref) async => const []),
          strengthStandardsProvider.overrideWith((ref) async {
            standardsReads++;
            return const StrengthStandards();
          }),
          trainingHeatmapProvider.overrideWith((ref) async {
            heatmapReads++;
            return const TrainingHeatmap();
          }),
          progressProvider.overrideWith((ref) async {
            progressReads++;
            return const Progress(
              level: LevelInfo(
                totalXp: 100,
                level: 2,
                levelXp: 50,
                levelXpNeeded: 200,
              ),
              league: 'BRONZE',
              weekXp: 100,
              leaguePosition: 3,
              leagueSize: 20,
            );
          }),
          leagueProvider.overrideWith((ref) async {
            leagueReads++;
            return const LeagueTable(
              league: 'BRONZE',
              promoteCount: 5,
              demoteCount: 5,
              standings: [],
            );
          }),
          streakProvider.overrideWith((ref) async {
            streakReads++;
            return Streak(currentStreak: 5, longestStreak: 10, multiplier: 1.5);
          }),
        ],
      );

      // Keep providers actively watched so invalidation triggers immediate re-evaluation
      final subs = [
        container.listen(strengthStandardsProvider, (_, __) {}),
        container.listen(trainingHeatmapProvider, (_, __) {}),
        container.listen(progressProvider, (_, __) {}),
        container.listen(leagueProvider, (_, __) {}),
        container.listen(streakProvider, (_, __) {}),
      ];
      addTearDown(() {
        for (final s in subs) {
          s.close();
        }
      });
      await tester.pumpAndSettle();

      await _scrollTo(tester, find.text('+500 ml'));
      await tester.tap(find.text('+500 ml'));
      await tester.pumpAndSettle();

      expect(spyRepo.updateMetricsCalls, 1);
      expect(standardsReads, greaterThanOrEqualTo(2));
      expect(heatmapReads, greaterThanOrEqualTo(2));
      expect(progressReads, greaterThanOrEqualTo(2));
      expect(leagueReads, greaterThanOrEqualTo(2));
      expect(streakReads, greaterThanOrEqualTo(2));
    });
  });

  group('MesocyclePlannerScreen (M1 + Luxury Polish)', () {
    testWidgets('invalidates myRoutines on generate, league & programDetail on complete, and programDetail on delete', (tester) async {
      final program = _sampleProgram(id: 42);
      final spyRepo = _SpyProgramRepository(program);
      var routinesReads = 0;
      var leagueReads = 0;
      var detailReads = 0;

      final container = await _pumpScreen(
        tester,
        const MesocyclePlannerScreen(),
        size: const Size(430, 900),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          programRepositoryProvider.overrideWithValue(spyRepo),
          activeProgramProvider.overrideWith((ref) async => program),
          programsProvider.overrideWith((ref) async => [program]),
          myRoutinesProvider.overrideWith((ref) async {
            routinesReads++;
            return const <Routine>[];
          }),
          leagueProvider.overrideWith((ref) async {
            leagueReads++;
            return const LeagueTable(
              league: 'GOLD',
              promoteCount: 5,
              demoteCount: 5,
              standings: [],
            );
          }),
          programDetailProvider(42).overrideWith((ref) async {
            detailReads++;
            return program;
          }),
          progressProvider.overrideWith((ref) async => const Progress(
                level: LevelInfo(
                  totalXp: 500,
                  level: 4,
                  levelXp: 100,
                  levelXpNeeded: 300,
                ),
                league: 'GOLD',
                weekXp: 150,
                leaguePosition: 2,
                leagueSize: 20,
              )),
        ],
      );

      final subs = [
        container.listen(myRoutinesProvider, (_, __) {}),
        container.listen(leagueProvider, (_, __) {}),
        container.listen(programDetailProvider(42), (_, __) {}),
      ];
      addTearDown(() {
        for (final s in subs) {
          s.close();
        }
      });
      await tester.pumpAndSettle();

      // History progress bar uses AnimatedProgressBar (zero LinearProgressIndicator)
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await _scrollTo(tester, find.byKey(const Key('mesocycle_history_card_42')));
      expect(find.byType(AnimatedProgressBar), findsWidgets);

      // 1. Complete day invalidates leagueProvider + programDetailProvider(42)
      final detailBeforeComplete = detailReads;
      final leagueBeforeComplete = leagueReads;
      await tester.scrollUntilVisible(
        find.byKey(const Key('mesocycle_complete_next_btn')),
        -220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('mesocycle_complete_next_btn')));
      await tester.pumpAndSettle();
      expect(spyRepo.completeDayCalls, 1);
      expect(leagueReads, greaterThan(leagueBeforeComplete));
      expect(detailReads, greaterThan(detailBeforeComplete));

      // 2. Generate program invalidates myRoutinesProvider
      final routinesBeforeGen = routinesReads;
      await tester.tap(find.byKey(const Key('mesocycle_appbar_new_btn')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('mesocycle_gen_submit_btn')));
      await tester.tap(find.byKey(const Key('mesocycle_gen_submit_btn')));
      await tester.pumpAndSettle();
      expect(spyRepo.generateCalls, 1);
      expect(routinesReads, greaterThan(routinesBeforeGen));

      // 3. Delete program invalidates programDetailProvider(42)
      final detailBeforeDelete = detailReads;
      await _scrollTo(tester, find.byKey(const Key('mesocycle_delete_42')));
      await tester.tap(find.byKey(const Key('mesocycle_delete_42')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Eliminar'));
      await tester.pumpAndSettle();
      expect(spyRepo.deleteCalls, 1);
      expect(detailReads, greaterThan(detailBeforeDelete));
    });
  });

  group('ClientDossierScreen (M10 + Luxury Polish)', () {
    testWidgets('assignProgram invalidates conversationsProvider and self program/routine providers when targeting self', (tester) async {
      final org = _org(id: 5, myRole: 'OWNER', myMembershipStatus: 'ACTIVE');
      final selfDossier = ClientDossier(
        organizationId: 5,
        userId: 1,
        username: 'coach_self',
        displayName: 'Coach Propio',
        membershipStatus: 'ACTIVE',
        assignedRoutines: [
          AssignedRoutineAdherence(
            routine: Routine(
              id: 77,
              creatorId: 1,
              creatorUsername: 'coach_self',
              name: 'Torso Pierna Club',
            ),
            targetDaysPerWeek: 4,
            completedThisWeek: 2,
            completedLast30d: 8,
            weeklyAdherencePct: 50,
          ),
        ],
      );
      final spyCoachingRepo = _SpyCoachingRepository(_sampleProgram(id: 88));

      var convReads = 0;
      var activeProgReads = 0;
      var programsReads = 0;
      var routinesReads = 0;

      final container = await _pumpScreen(
        tester,
        const ClientDossierScreen(orgId: 5, userId: 1),
        size: const Size(430, 900),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          coachingRepositoryProvider.overrideWithValue(spyCoachingRepo),
          clientDossierProvider((orgId: 5, clientUserId: 1))
              .overrideWith((ref) async => selfDossier),
          organizationDetailProvider(5).overrideWith(
            (ref) async => OrganizationDetail(
              organization: org,
              occupancyPercent: 20,
              checkInsToday: 4,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
          conversationsProvider.overrideWith((ref) async {
            convReads++;
            return const <Conversation>[];
          }),
          activeProgramProvider.overrideWith((ref) async {
            activeProgReads++;
            return null;
          }),
          programsProvider.overrideWith((ref) async {
            programsReads++;
            return const <TrainingProgram>[];
          }),
          myRoutinesProvider.overrideWith((ref) async {
            routinesReads++;
            return const <Routine>[];
          }),
        ],
      );

      final subs = [
        container.listen(conversationsProvider, (_, __) {}),
        container.listen(activeProgramProvider, (_, __) {}),
        container.listen(programsProvider, (_, __) {}),
        container.listen(myRoutinesProvider, (_, __) {}),
      ];
      addTearDown(() {
        for (final s in subs) {
          s.close();
        }
      });
      await tester.pumpAndSettle();

      // Luxury checks: AnimatedProgressBar replaces LinearProgressIndicator & RefreshIndicator is styled
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(AnimatedProgressBar), findsWidgets);
      final refresh = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator));
      expect(refresh.backgroundColor, AppTheme.card);

      final convBefore = convReads;
      final activeBefore = activeProgReads;
      final progsBefore = programsReads;
      final routinesBefore = routinesReads;

      await tester.tap(find.text('Asignar Mesociclo IA'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Generar y asignar mesociclo IA'));
      await tester.tap(find.text('Generar y asignar mesociclo IA'));
      await tester.pumpAndSettle();

      expect(spyCoachingRepo.assignProgramCalls, 1);
      expect(convReads, greaterThan(convBefore));
      expect(activeProgReads, greaterThan(activeBefore));
      expect(programsReads, greaterThan(progsBefore));
      expect(routinesReads, greaterThan(routinesBefore));
    });
  });

  group('PaginatedCommentsNotifier & CommentsSheet (H8 Part 2)', () {
    test('appendComment appends without collapsing loaded pages and deduplicates across loadMore', () async {
      final page0Items = List.generate(
        20,
        (i) => Comment(
          id: i + 1,
          authorId: 2,
          authorUsername: 'u${i + 1}',
          content: 'Comentario #${i + 1}',
          createdAt: '2026-12-05T10:${i.toString().padLeft(2, '0')}:00Z',
        ),
      );
      final page1Items = List.generate(
        5,
        (i) => Comment(
          id: 21 + i,
          authorId: 3,
          authorUsername: 'u${21 + i}',
          content: 'Comentario #${21 + i}',
          createdAt: '2026-12-05T11:${i.toString().padLeft(2, '0')}:00Z',
        ),
      );
      final created = Comment(
        id: 26,
        authorId: 1,
        authorUsername: 'ana',
        content: 'Nuevo comentario al final',
        createdAt: '2026-12-05T12:00:00Z',
      );
      final spyRepo = _SpySocialRepository(
        pages: {
          0: PagedResponse<Comment>(
            content: page0Items,
            page: 0,
            size: 20,
            totalElements: 25,
            totalPages: 2,
            last: false,
          ),
          1: PagedResponse<Comment>(
            content: page1Items,
            page: 1,
            size: 20,
            totalElements: 25,
            totalPages: 2,
            last: true,
          ),
        },
        nextCreated: created,
      );

      final container = ProviderContainer(
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          socialRepositoryProvider.overrideWithValue(spyRepo),
        ],
      );
      addTearDown(container.dispose);

      // Subscribe so autoDispose stays alive
      final sub = container.listen(paginatedCommentsProvider(99), (_, __) {});
      addTearDown(sub.close);

      await Future<void>.delayed(const Duration(milliseconds: 20));
      var st = container.read(paginatedCommentsProvider(99));
      expect(st.items.length, 20);
      expect(st.page, 0);
      expect(st.hasMore, isTrue);

      await container.read(paginatedCommentsProvider(99).notifier).loadMore();
      st = container.read(paginatedCommentsProvider(99));
      expect(st.items.length, 25);
      expect(st.page, 1);
      expect(st.hasMore, isFalse);

      final callsBeforeAppend = spyRepo.getCommentsPagedCalls;
      container.read(paginatedCommentsProvider(99).notifier).appendComment(created);
      st = container.read(paginatedCommentsProvider(99));
      expect(st.items.length, 26);
      expect(st.items.last.id, 26);
      expect(st.page, 1); // Did NOT collapse back to page 0!
      expect(spyRepo.getCommentsPagedCalls, callsBeforeAppend);

      // Duplicate append is ignored cleanly
      container.read(paginatedCommentsProvider(99).notifier).appendComment(created);
      expect(container.read(paginatedCommentsProvider(99)).items.length, 26);
    });

    test('appendComment while hasMore=true keeps chronological order when loadMore later fetches canonical copy', () async {
      final page0 = [
        Comment(id: 1, authorId: 2, authorUsername: 'a', content: 'C1', createdAt: '2026-12-05T10:00:00Z'),
        Comment(id: 2, authorId: 2, authorUsername: 'a', content: 'C2', createdAt: '2026-12-05T10:01:00Z'),
      ];
      final created = Comment(
        id: 5,
        authorId: 1,
        authorUsername: 'me',
        content: 'C5 nuevo',
        createdAt: '2026-12-05T10:05:00Z',
      );
      final page1 = [
        Comment(id: 3, authorId: 2, authorUsername: 'a', content: 'C3', createdAt: '2026-12-05T10:02:00Z'),
        Comment(id: 4, authorId: 2, authorUsername: 'a', content: 'C4', createdAt: '2026-12-05T10:03:00Z'),
        created,
      ];
      final spyRepo = _SpySocialRepository(
        pages: {
          0: PagedResponse<Comment>(content: page0, page: 0, size: 2, totalElements: 5, totalPages: 2, last: false),
          1: PagedResponse<Comment>(content: page1, page: 1, size: 2, totalElements: 5, totalPages: 2, last: true),
        },
        nextCreated: created,
      );

      final container = ProviderContainer(
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          socialRepositoryProvider.overrideWithValue(spyRepo),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(paginatedCommentsProvider(77), (_, __) {});
      addTearDown(sub.close);

      await Future<void>.delayed(const Duration(milliseconds: 20));
      container.read(paginatedCommentsProvider(77).notifier).appendComment(created);
      expect(container.read(paginatedCommentsProvider(77)).items.map((c) => c.id).toList(), [1, 2, 5]);

      await container.read(paginatedCommentsProvider(77).notifier).loadMore();
      expect(
        container.read(paginatedCommentsProvider(77)).items.map((c) => c.id).toList(),
        [1, 2, 3, 4, 5],
      );
    });

    testWidgets('CommentsSheet appends new comment without collapsing loaded page 1 back to page 0', (tester) async {
      final spyRepo = _SpySocialRepository(
        pages: {
          0: PagedResponse<Comment>(
            content: [
              Comment(id: 1, authorId: 2, authorUsername: 'mario', content: 'Primero', createdAt: '2026-12-05T10:00:00Z'),
            ],
            page: 0,
            size: 1,
            totalElements: 2,
            totalPages: 2,
            last: false,
          ),
          1: PagedResponse<Comment>(
            content: [
              Comment(id: 2, authorId: 3, authorUsername: 'elena', content: 'Segundo en pagina 1', createdAt: '2026-12-05T10:05:00Z'),
            ],
            page: 1,
            size: 1,
            totalElements: 2,
            totalPages: 2,
            last: true,
          ),
        },
        nextCreated: Comment(
          id: 3,
          authorId: 1,
          authorUsername: 'ana',
          content: 'Tercero instantáneo',
          createdAt: '2026-12-05T10:10:00Z',
        ),
      );
      var callbackCount = 0;

      await _pumpScreen(
        tester,
        Scaffold(
          body: CommentsSheet(
            postId: 55,
            onCommentAdded: () => callbackCount++,
          ),
        ),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          socialRepositoryProvider.overrideWithValue(spyRepo),
        ],
      );
      await tester.pumpAndSettle();

      // Load page 1
      await tester.tap(find.text('Cargar más'));
      await tester.pumpAndSettle();
      expect(find.text('Segundo en pagina 1'), findsOneWidget);
      final pagedCallsBeforeSend = spyRepo.getCommentsPagedCalls;

      // Submit a new comment
      await tester.enterText(find.byType(TextField), 'Tercero instantáneo');
      await tester.tap(find.byTooltip('Enviar comentario'));
      await tester.pumpAndSettle();

      expect(spyRepo.addCommentCalls, 1);
      expect(callbackCount, 1);
      expect(spyRepo.getCommentsPagedCalls, pagedCallsBeforeSend); // No page-0 reset!
      expect(find.text('Primero'), findsOneWidget);
      expect(find.text('Segundo en pagina 1'), findsOneWidget);
      expect(find.text('Tercero instantáneo'), findsOneWidget);
    });
  });

  group('Flagship Luxury Polish & Reduced Motion (Dashboard, Stats, AnatomyStudio, B2B, Kiosk)', () {
    testWidgets('DashboardScreen passes pumpAndSettle with disableAnimations=true and renders Hero AppCard + AnimatedProgressBar', (tester) async {
      final profile = UserProfile(
        id: 1,
        username: 'ana',
        displayName: 'Ana Atleta',
        createdAt: '2026-01-01T00:00:00Z',
        weeklyGoal: 4,
        onboardingCompleted: true,
      );
      final boss = BossFight(
        id: 1,
        name: 'Titán de Hierro',
        title: 'Coloso',
        theme: 'FIRE',
        weekStart: '2026-12-01',
        maxHp: 10000,
        currentHp: 4500,
        hpPercent: 45.0,
        myDamage: 1200,
        rewardXp: 250,
        defeated: false,
        totalContributors: 14,
      );

      await _pumpScreen(
        tester,
        const DashboardScreen(),
        disableAnimations: true,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          myProfileProvider.overrideWith((ref) async => profile),
          weeklySummaryProvider.overrideWith(
            (ref) async => WeeklySummary(
              totalWorkouts: 2,
              totalVolume: 12400,
              volumeChangePercent: 12.5,
              currentStreak: 4,
              newPRs: const [],
            ),
          ),
          streakProvider.overrideWith(
            (ref) async => Streak(currentStreak: 4, longestStreak: 9, multiplier: 1.4),
          ),
          myRanksProvider.overrideWith((ref) async => const <UserRank>[]),
          personalRecordsProvider.overrideWith((ref) async => const <PersonalRecord>[]),
          challengesProvider.overrideWith((ref) async => const <Challenge>[]),
          progressProvider.overrideWith(
            (ref) async => const Progress(
              level: LevelInfo(
                totalXp: 420,
                level: 3,
                levelXp: 120,
                levelXpNeeded: 300,
              ),
              league: 'SILVER',
              weekXp: 120,
              leaguePosition: 4,
              leagueSize: 25,
            ),
          ),
          recoveryProvider.overrideWith(
            (ref) async => Recovery(overall: 88, muscles: const []),
          ),
          currentBossProvider.overrideWith((ref) async => boss),
          myOrganizationsProvider.overrideWith((ref) async => const []),
          wellnessOverviewProvider.overrideWith((ref) async => _wellnessOverview()),
          activeProgramProvider.overrideWith((ref) async => _sampleProgram()),
          activeWorkoutProvider.overrideWith((ref) => _IdleWorkoutNotifier(ref)),
        ],
      );

      // Must settle cleanly without hanging on _WrappedBanner or XpBar repeat animations!
      await tester.pumpAndSettle();

      // _WeeklyHero uses AppCard(variant: AppCardVariant.hero)
      final heroCards = tester
          .widgetList<AppCard>(find.byType(AppCard))
          .where((c) => c.variant == AppCardVariant.hero)
          .toList();
      expect(heroCards, isNotEmpty);

      // Boss banner & active mesocycle use AnimatedProgressBar, zero raw LinearProgressIndicator
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(AnimatedProgressBar), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('StatsScreen & AnatomyStudioScreen settle cleanly under reduced motion with AnimatedSwitcher', (tester) async {
      await _pumpScreen(
        tester,
        const StatsScreen(),
        disableAnimations: true,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          weeklyVolumeProvider.overrideWith((ref) async => const <VolumeData>[]),
          muscleDistributionProvider.overrideWith((ref) async => const <MuscleDistribution>[]),
          personalRecordsProvider.overrideWith((ref) async => const <PersonalRecord>[]),
          weeklySummaryProvider.overrideWith(
            (ref) async => WeeklySummary(
              totalWorkouts: 3,
              totalVolume: 18500,
              volumeChangePercent: 8.0,
              currentStreak: 3,
              newPRs: const [],
            ),
          ),
          trainingHeatmapProvider.overrideWith((ref) async => const TrainingHeatmap()),
          strengthStandardsProvider.overrideWith((ref) async => const StrengthStandards()),
        ],
      );
      await tester.pumpAndSettle();
      final statsTitle = tester.widget<Text>(find.text('Estadísticas'));
      expect(statsTitle.maxLines, 1);
      expect(statsTitle.overflow, TextOverflow.ellipsis);
      expect(tester.takeException(), isNull);
      await _unmountScreen(tester);

      await _pumpScreen(
        tester,
        const AnatomyStudioScreen(),
        disableAnimations: true,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          recoveryProvider.overrideWith((ref) async => Recovery(overall: 92, muscles: const [])),
          myRanksProvider.overrideWith((ref) async => const <UserRank>[]),
          allExercisesProvider.overrideWith((ref) async => const <Exercise>[]),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.byType(AnimatedSwitcher), findsWidgets);

      await tester.tap(find.byKey(const Key('anatomy_mode_ranks')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('anatomy_tab_biomechanics')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('biomechanics_demo_3d')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ReceptionKioskScreen uses ClubSkeleton on loading and exposes search clear tooltip', (tester) async {
      final pendingDetail = Completer<OrganizationDetail>();
      await _pumpScreen(
        tester,
        const ReceptionKioskScreen(orgId: 10),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          webSocketServiceProvider.overrideWith((ref) => _TestWsService(ref)),
          organizationDetailProvider(10).overrideWith((ref) => pendingDetail.future),
          b2bDashboardProvider(10).overrideWith((ref) => Completer<B2bDashboard>().future),
        ],
      );

      expect(find.byType(ClubSkeleton), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await _unmountScreen(tester);

      // Now render loaded state and verify clear search tooltip
      final org = _org(id: 10);
      final dash = B2bDashboard(
        organization: org,
        totalMembers: 1,
        activeMembers: 1,
        trialMembers: 0,
        expiredMembers: 0,
        estimatedMrrEur: 49,
        mrrAtRiskEur: 0,
        saasPlanMonthlyEur: 249,
        liveOccupancy: 5,
        occupancyPercent: 10,
        checkInsToday: 5,
        checkInsLast7Days: 30,
        retentionRatePct: 95,
        activeParticipationPct: 80,
        atRiskCount: 0,
        members: const [
          OrganizationMemberItem(
            userId: 2,
            username: 'carlos',
            displayName: 'Carlos Socio',
            role: 'MEMBER',
            membershipStatus: 'ACTIVE',
            planName: 'Plan Pro',
            monthlyPriceEur: 49,
            sessionsLast30Days: 10,
            checkInsLast30Days: 10,
            daysInactive: 1,
            churnRiskScore: 10,
            churnRiskLevel: 'LOW',
            churnReason: '',
          ),
        ],
        atRiskMembers: const [],
        recentCheckIns: const [],
        departments: const [],
        peakHours: const [],
      );
      await _pumpScreen(
        tester,
        const ReceptionKioskScreen(orgId: 10),
        size: const Size(1200, 900),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          webSocketServiceProvider.overrideWith((ref) => _TestWsService(ref)),
          organizationDetailProvider(10).overrideWith(
            (ref) async => OrganizationDetail(
              organization: org,
              occupancyPercent: 10,
              checkInsToday: 5,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
          b2bDashboardProvider(10).overrideWith((ref) async => dash),
        ],
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Buscar socio por nombre, @usuario o token...'),
        'Carlos',
      );
      await tester.pump();
      expect(find.byTooltip('Limpiar búsqueda'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('B2bDashboardScreen exposes search clear tooltips and uses AnimatedProgressBar with styled RefreshIndicator', (tester) async {
      final org = _org(id: 10, myRole: 'OWNER', myMembershipStatus: 'ACTIVE');
      final dash = B2bDashboard(
        organization: org,
        totalMembers: 10,
        activeMembers: 8,
        trialMembers: 1,
        expiredMembers: 1,
        estimatedMrrEur: 490,
        mrrAtRiskEur: 49,
        saasPlanMonthlyEur: 249,
        liveOccupancy: 12,
        occupancyPercent: 15,
        checkInsToday: 14,
        checkInsLast7Days: 80,
        retentionRatePct: 92,
        activeParticipationPct: 80,
        atRiskCount: 1,
        members: const [],
        atRiskMembers: const [],
        recentCheckIns: const [],
        departments: const [
          DepartmentStat(
            department: 'Ingeniería',
            members: 10,
            activeMembers: 8,
            totalWorkouts30d: 45,
            participationPct: 80,
          ),
        ],
        peakHours: const [],
      );
      final roster = CoachingRoster(
        organizationId: 10,
        coaches: const [],
        clients: const [
          ClientRosterCard(
            userId: 3,
            username: 'lucia',
            displayName: 'Lucía Cliente',
            membershipStatus: 'ACTIVE',
            workoutsThisWeek: 3,
            workoutsLast30d: 12,
            weeklyAdherencePct: 75,
            pinnedNotesCount: 0,
            churnRiskLevel: 'LOW',
            churnRiskScore: 15,
          ),
        ],
      );
      final analytics = CoachingAnalytics(
        organizationId: 10,
        coachedMemberCount: 5,
        uncoachedMemberCount: 5,
        coachedRetentionPct: 95,
        uncoachedRetentionPct: 78,
        retentionLiftPct: 17,
        coachedAvgWorkouts30d: 12,
        uncoachedAvgWorkouts30d: 7,
        trainers: const [
          TrainerUtilization(
            coachUserId: 1,
            coachName: 'Coach Ana',
            assignedClients: 5,
            capacity: 20,
            utilizationPct: 25,
            avgClientWorkouts30d: 12,
            atRiskClients: 0,
            notesLast30d: 4,
            nudgesLast30d: 2,
          ),
        ],
      );

      await _pumpScreen(
        tester,
        const B2bDashboardScreen(orgId: 10),
        size: const Size(1200, 900),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          b2bDashboardProvider(10).overrideWith((ref) async => dash),
          organizationDetailProvider(10).overrideWith(
            (ref) async => OrganizationDetail(
              organization: org,
              occupancyPercent: 15,
              checkInsToday: 14,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
          coachingAnalyticsProvider(10).overrideWith((ref) async => analytics),
          coachingTemplatesProvider(10).overrideWith((ref) async => const <Routine>[]),
          coachingRosterProvider.overrideWith((ref, params) async => roster),
        ],
      );
      await tester.pumpAndSettle();

      // Overview tab: AnimatedProgressBar on department bar, zero deterministic LinearProgressIndicator, styled RefreshIndicator
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(AnimatedProgressBar), findsWidgets);
      final overviewRefresh = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator).first);
      expect(overviewRefresh.backgroundColor, AppTheme.card);

      // Retención IA tab: clear search tooltip
      await tester.tap(find.text('Retención IA'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Buscar por nombre, @usuario o tarifa...'),
        'ana',
      );
      await tester.pump();
      expect(find.byTooltip('Limpiar búsqueda'), findsOneWidget);

      // Coaching CRM tab: clear search tooltip + AnimatedProgressBar on trainer & client adherence
      await tester.tap(find.text('Coaching CRM'));
      await tester.pumpAndSettle();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(AnimatedProgressBar), findsWidgets);
      await _scrollTo(
        tester,
        find.widgetWithText(TextField, 'Buscar cliente por nombre o @usuario...'),
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Buscar cliente por nombre o @usuario...'),
        'Lucía',
      );
      await tester.pump();
      expect(find.byTooltip('Limpiar búsqueda'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Deep Review Adversarial Edge Cases (Concurrency, Bounds, Non-Self M10, Rich Populated State, BrandTheme)', () {
    testWidgets('WellnessScreen _BiometricsSheet enforces stack-wide 25..350 kg weight bounds', (tester) async {
      final spyRepo = _SpyWellnessRepository(
        overview: _wellnessOverview(),
        measurements: const BodyMeasurementOverview(),
      );

      await _pumpScreen(
        tester,
        const WellnessScreen(),
        size: const Size(430, 900),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          wellnessRepositoryProvider.overrideWithValue(spyRepo),
          wellnessOverviewProvider.overrideWith((ref) async => _wellnessOverview()),
          bodyMeasurementsProvider.overrideWith((ref) async => const BodyMeasurementOverview()),
          myOrganizationsProvider.overrideWith((ref) async => const []),
        ],
      );

      await _scrollTo(tester, find.text('Actualizar biometría y sueño'));
      await tester.tap(find.text('Actualizar biometría y sueño'));
      await tester.pumpAndSettle();

      // Out-of-bounds (< 25 kg) must show standardized 25..350 error
      await tester.enterText(find.widgetWithText(TextField, 'Peso corporal (kg)'), '24.5');
      await tester.tap(find.text('Actualizar estado diario'));
      await tester.pumpAndSettle();
      expect(find.text('Entre 25 y 350 kg'), findsOneWidget);
      expect(spyRepo.updateMetricsCalls, 0);

      // Out-of-bounds (> 350 kg) must also be rejected
      await tester.enterText(find.widgetWithText(TextField, 'Peso corporal (kg)'), '351');
      await tester.tap(find.text('Actualizar estado diario'));
      await tester.pumpAndSettle();
      expect(find.text('Entre 25 y 350 kg'), findsOneWidget);
      expect(spyRepo.updateMetricsCalls, 0);

      // Valid boundary 27.5 kg (previously wrongly rejected by 30..250!) must succeed
      await tester.enterText(find.widgetWithText(TextField, 'Peso corporal (kg)'), '27.5');
      await tester.tap(find.text('Actualizar estado diario'));
      await tester.pumpAndSettle();
      expect(spyRepo.updateMetricsCalls, 1);
      expect(spyRepo.lastMetricsWeightKg, 27.5);
    });

    testWidgets('WellnessScreen M5 past-day measurement prefills selected date notes, clears with empty string & invalidates heatmap', (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final yesterday = today.subtract(const Duration(days: 1));
      String fmt(DateTime d) =>
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final yesterdayIso = fmt(yesterday);
      final todayIso = fmt(today);

      final yesterdaysMeasurement = BodyMeasurement(
        id: 11,
        measuredOn: yesterdayIso,
        weightKg: 81.2,
        notes: 'Nota de ayer a borrar',
      );
      final todaysMeasurement = BodyMeasurement(
        id: 12,
        measuredOn: todayIso,
        weightKg: 80.5,
        notes: null,
      );
      final bmOverview = BodyMeasurementOverview(
        latest: todaysMeasurement,
        baseline: yesterdaysMeasurement,
        history: [yesterdaysMeasurement, todaysMeasurement],
      );
      final spyRepo = _SpyWellnessRepository(
        overview: _wellnessOverview(),
        measurements: bmOverview,
      );
      var heatmapReads = 0;

      final container = await _pumpScreen(
        tester,
        const WellnessScreen(),
        size: const Size(430, 900),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          wellnessRepositoryProvider.overrideWithValue(spyRepo),
          wellnessOverviewProvider.overrideWith((ref) async => _wellnessOverview()),
          bodyMeasurementsProvider.overrideWith((ref) async => bmOverview),
          myOrganizationsProvider.overrideWith((ref) async => const []),
          trainingHeatmapProvider.overrideWith((ref) async {
            heatmapReads++;
            return const TrainingHeatmap();
          }),
        ],
      );
      final heatmapSub = container.listen(trainingHeatmapProvider, (_, __) {});
      addTearDown(heatmapSub.close);
      await tester.pumpAndSettle();

      // Switch day switcher to yesterday (-1)
      await tester.tap(find.byTooltip('Día anterior'));
      await tester.pumpAndSettle();

      // Open measurement sheet: must prefill yesterday's measurement & note (not today's null note!)
      await _scrollTo(tester, find.byKey(const Key('wellness_add_measurement_btn')));
      await tester.tap(find.byKey(const Key('wellness_add_measurement_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Nota de ayer a borrar'), findsOneWidget);

      final heatmapBefore = heatmapReads;
      await tester.enterText(find.widgetWithText(TextField, 'Notas (opcional)'), '');
      await tester.tap(find.byKey(const Key('save_body_measurement_btn')));
      await tester.pumpAndSettle();

      expect(spyRepo.upsertMeasurementCalls, 1);
      expect(spyRepo.lastMeasuredOn, yesterdayIso);
      expect(spyRepo.notesPassedToUpsert, isTrue);
      expect(spyRepo.lastMeasurementNotes, '');
      expect(heatmapReads, greaterThan(heatmapBefore));
    });

    testWidgets('ClubHubScreen _toggleBooking handles NO_SHOW explicitly without showing Reserva cancelada', (tester) async {
      final org = _org(myRole: 'MEMBER', myMembershipStatus: 'ACTIVE');
      final staleClass = _gymClass(id: 9, title: 'Spinning Nocturno', myBookingStatus: 'CONFIRMED');
      final spyRepo = _SpyOrganizationRepository()
        ..nextBookReturn = _gymClass(id: 9, title: 'Spinning Nocturno', myBookingStatus: 'NO_SHOW');
      final detail = OrganizationDetail(
        organization: org,
        occupancyPercent: 25,
        checkInsToday: 8,
        upcomingClasses: [staleClass],
        announcements: const [],
        leaderboard: const [],
      );

      await _pumpScreen(
        tester,
        const ClubHubScreen(),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          organizationRepositoryProvider.overrideWithValue(spyRepo),
          myOrganizationsProvider.overrideWith((ref) async => [org]),
          organizationDetailProvider(org.id).overrideWith((ref) async => detail),
          orgChallengesProvider(org.id).overrideWith((ref) async => const []),
        ],
      );

      await _scrollTo(tester, find.text('Cancelar'));
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();

      expect(spyRepo.cancelCalls, 1);
      expect(find.text('Falta registrada en Spinning Nocturno'), findsOneWidget);
      expect(find.text('Reserva cancelada'), findsNothing);
    });

    testWidgets('ClientDossierScreen M10 non-self assignProgram invalidates conversationsProvider ONLY (not self programs/routines)', (tester) async {
      final org = _org(id: 5, myRole: 'OWNER', myMembershipStatus: 'ACTIVE');
      const otherClientDossier = ClientDossier(
        organizationId: 5,
        userId: 99, // Different from currentUserId (1)
        username: 'cliente_externo',
        displayName: 'Cliente Externo',
        membershipStatus: 'ACTIVE',
      );
      final spyCoachingRepo = _SpyCoachingRepository(_sampleProgram(id: 89));

      var convReads = 0;
      var activeProgReads = 0;
      var programsReads = 0;
      var routinesReads = 0;

      final container = await _pumpScreen(
        tester,
        const ClientDossierScreen(orgId: 5, userId: 99),
        size: const Size(430, 900),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          coachingRepositoryProvider.overrideWithValue(spyCoachingRepo),
          clientDossierProvider((orgId: 5, clientUserId: 99))
              .overrideWith((ref) async => otherClientDossier),
          organizationDetailProvider(5).overrideWith(
            (ref) async => OrganizationDetail(
              organization: org,
              occupancyPercent: 20,
              checkInsToday: 4,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
          conversationsProvider.overrideWith((ref) async {
            convReads++;
            return const <Conversation>[];
          }),
          activeProgramProvider.overrideWith((ref) async {
            activeProgReads++;
            return null;
          }),
          programsProvider.overrideWith((ref) async {
            programsReads++;
            return const <TrainingProgram>[];
          }),
          myRoutinesProvider.overrideWith((ref) async {
            routinesReads++;
            return const <Routine>[];
          }),
        ],
      );

      final subs = [
        container.listen(conversationsProvider, (_, __) {}),
        container.listen(activeProgramProvider, (_, __) {}),
        container.listen(programsProvider, (_, __) {}),
        container.listen(myRoutinesProvider, (_, __) {}),
      ];
      addTearDown(() {
        for (final s in subs) {
          s.close();
        }
      });
      await tester.pumpAndSettle();

      final convBefore = convReads;
      final activeBefore = activeProgReads;
      final progsBefore = programsReads;
      final routinesBefore = routinesReads;

      await tester.tap(find.text('Asignar Mesociclo IA'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Generar y asignar mesociclo IA'));
      await tester.tap(find.text('Generar y asignar mesociclo IA'));
      await tester.pumpAndSettle();

      expect(spyCoachingRepo.assignProgramCalls, 1);
      expect(convReads, greaterThan(convBefore));
      expect(activeProgReads, activeBefore);
      expect(programsReads, progsBefore);
      expect(routinesReads, routinesBefore);
    });

    test('PaginatedCommentsNotifier preserves appendComment across in-flight reset & loadMore and never resurrects deleted items', () async {
      final page0Gate = Completer<void>();
      final page1Gate = Completer<void>();
      final c1 = Comment(id: 1, authorId: 2, authorUsername: 'a', content: 'C1', createdAt: '2026-12-05T10:00:00Z');
      final c2 = Comment(id: 2, authorId: 2, authorUsername: 'a', content: 'C2', createdAt: '2026-12-05T10:01:00Z');
      final c3 = Comment(id: 3, authorId: 2, authorUsername: 'a', content: 'C3', createdAt: '2026-12-05T10:02:00Z');
      final cDuringReset = Comment(id: 10, authorId: 1, authorUsername: 'me', content: 'Durante carga inicial', createdAt: '2026-12-05T10:05:00Z');
      final cDuringLoadMore = Comment(id: 11, authorId: 1, authorUsername: 'me', content: 'Durante loadMore', createdAt: '2026-12-05T10:06:00Z');

      final spyRepo = _SpySocialRepository(
        pages: {
          0: PagedResponse<Comment>(content: [c1], page: 0, size: 1, totalElements: 3, totalPages: 2, last: false),
          1: PagedResponse<Comment>(content: [c2, c3], page: 1, size: 2, totalElements: 3, totalPages: 2, last: true),
        },
        pageGates: {0: page0Gate, 1: page1Gate},
        nextCreated: cDuringReset,
      );

      final container = ProviderContainer(
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          socialRepositoryProvider.overrideWithValue(spyRepo),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(paginatedCommentsProvider(303), (_, __) {});
      addTearDown(sub.close);

      // 1. User posts while initial page-0 load is still in flight
      final notifier = container.read(paginatedCommentsProvider(303).notifier);
      notifier.appendComment(cDuringReset);
      expect(container.read(paginatedCommentsProvider(303)).items.map((c) => c.id).toList(), [10]);

      // Release page-0 response (older snapshot without comment 10): comment 10 MUST survive at tail!
      page0Gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(paginatedCommentsProvider(303)).items.map((c) => c.id).toList(), [1, 10]);

      // 2. Start loadMore() (page 1 in flight), append comment 11, then delete comment 10 while page 1 is in flight
      final loadMoreFuture = notifier.loadMore();
      notifier.appendComment(cDuringLoadMore);
      await notifier.deleteComment(10);
      expect(container.read(paginatedCommentsProvider(303)).items.map((c) => c.id).toList(), [1, 11]);

      // Release page 1 ([c2, c3]): order MUST be [1, 2, 3, 11] and deleted comment 10 MUST NOT resurrect!
      page1Gate.complete();
      await loadMoreFuture;
      final finalState = container.read(paginatedCommentsProvider(303));
      expect(finalState.items.map((c) => c.id).toList(), [1, 2, 3, 11]);
      expect(finalState.hasMore, isFalse);
    });

    testWidgets('DashboardScreen settles with rich populated state (ranks, radar, biomechanics, suggestion, challenge, club) on mobile & desktop', (tester) async {
      final customBrand = BrandTheme.fromColors(
        primary: const Color(0xFFFF6B00),
        secondary: const Color(0xFF00E5A0),
        isWhiteLabeled: true,
      );
      final club = _org(id: 10, brandColor: '#FF6B00', secondaryColor: '#00E5A0');
      final profile = UserProfile(
        id: 1,
        username: 'ana',
        displayName: 'Ana Atleta',
        createdAt: '2026-01-01T00:00:00Z',
        weeklyGoal: 4,
        onboardingCompleted: true,
      );
      final ranks = [
        UserRank(muscleGroup: 'CHEST', currentRank: 'GOLD_2', rankPoints: 600, best1RM: 95, totalVolume: 12000),
        UserRank(muscleGroup: 'BACK', currentRank: 'PLATINUM_1', rankPoints: 820, best1RM: 110, totalVolume: 15000),
        UserRank(muscleGroup: 'QUADS', currentRank: 'GOLD_1', rankPoints: 540, best1RM: 130, totalVolume: 18000),
        UserRank(muscleGroup: 'SHOULDERS', currentRank: 'SILVER_3', rankPoints: 410, best1RM: 65, totalVolume: 7000),
      ];
      final richRecovery = Recovery(
        overall: 86,
        muscles: const [
          MuscleRecovery(muscleGroup: 'CHEST', recovery: 92, status: 'FRESH', hoursUntilFresh: 0, recentSets: 8),
          MuscleRecovery(muscleGroup: 'BACK', recovery: 68, status: 'RECOVERING', hoursUntilFresh: 14, recentSets: 12),
        ],
        suggestion: const WorkoutSuggestion(
          type: 'PUSH',
          title: 'Empuje Hipertrofia',
          reason: 'Pecho y hombros al 92% de recuperación.',
          readiness: 86,
          muscles: ['CHEST', 'SHOULDERS'],
          exercises: [
            SuggestedExercise(
              exerciseId: 1,
              name: 'Press Banca',
              muscleGroup: 'CHEST',
              category: 'COMPOUND',
              sets: 4,
              reps: 8,
              restSeconds: 120,
            ),
          ],
        ),
        biomechanics: const BiomechanicsReport(
          pushSets: 14,
          pullSets: 12,
          pushPullRatio: 1.16,
          upperSets: 26,
          lowerSets: 14,
          upperLowerRatio: 1.85,
          setsLast7Days: 40,
          balanceScore: 84,
          alerts: ['Añade 2 series extra de tracción horizontal.'],
          deloadRecommended: false,
          deloadShieldActive: false,
          deloadCooldownDays: 0,
        ),
      );
      final challenges = [
        Challenge(
          id: 7,
          title: 'Reto Club Diciembre',
          description: 'Acumula 15 sesiones',
          type: 'MONTHLY',
          scope: 'ORGANIZATION',
          organizationId: 10,
          organizationName: club.name,
          endDate: '2026-12-31',
          participantCount: 42,
          joined: true,
          myProgress: 8,
        ),
      ];

      final sharedOverrides = <Override>[
        currentUserIdProvider.overrideWithValue(1),
        myProfileProvider.overrideWith((ref) async => profile),
        weeklySummaryProvider.overrideWith(
          (ref) async => WeeklySummary(
            totalWorkouts: 3,
            totalVolume: 21400,
            volumeChangePercent: 14.0,
            currentStreak: 6,
            newPRs: const [],
          ),
        ),
        streakProvider.overrideWith(
          (ref) async => Streak(currentStreak: 6, longestStreak: 14, multiplier: 1.6, frozenByWellness: true),
        ),
        myRanksProvider.overrideWith((ref) async => ranks),
        personalRecordsProvider.overrideWith((ref) async => const <PersonalRecord>[]),
        challengesProvider.overrideWith((ref) async => challenges),
        progressProvider.overrideWith(
          (ref) async => const Progress(
            level: LevelInfo(totalXp: 1200, level: 6, levelXp: 200, levelXpNeeded: 500),
            league: 'GOLD',
            weekXp: 260,
            leaguePosition: 2,
            leagueSize: 20,
          ),
        ),
        recoveryProvider.overrideWith((ref) async => richRecovery),
        currentBossProvider.overrideWith(
          (ref) async => BossFight(
            id: 2,
            name: 'Gólem de Acero',
            title: 'Jefe Semanal',
            theme: 'FIRE',
            weekStart: '2026-12-01',
            maxHp: 10000,
            currentHp: 6200,
            hpPercent: 62.0,
            myDamage: 800,
            rewardXp: 300,
            defeated: false,
            totalContributors: 18,
          ),
        ),
        myOrganizationsProvider.overrideWith((ref) async => [club]),
        activeOrganizationProvider.overrideWithValue(club),
        wellnessOverviewProvider.overrideWith((ref) async => _wellnessOverview()),
        activeProgramProvider.overrideWith((ref) async => _sampleProgram()),
        activeWorkoutProvider.overrideWith((ref) => _IdleWorkoutNotifier(ref)),
      ];

      // 1. Mobile 360x640 @ 1.25x with reduced motion
      await _pumpScreen(
        tester,
        const DashboardScreen(),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        brand: customBrand,
        overrides: sharedOverrides,
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Búsqueda rápida (Ctrl+K)'), findsOneWidget);
      await _scrollTo(tester, find.byType(AnatomyViewer3D));
      final viewer = tester.widget<AnatomyViewer3D>(find.byType(AnatomyViewer3D));
      expect(viewer.accentColor, customBrand.primary);
      expect(tester.takeException(), isNull);
      await _unmountScreen(tester);

      // 2. Desktop 1280x800 @ 1.0x with reduced motion
      await _pumpScreen(
        tester,
        const DashboardScreen(),
        size: const Size(1280, 800),
        disableAnimations: true,
        brand: customBrand,
        overrides: sharedOverrides,
      );
      await tester.pumpAndSettle();
      expect(find.text('Simetría'), findsOneWidget);
      expect(find.text('Reto Club Diciembre'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('StatsScreen populated state settles under both reduced motion and full animations', (tester) async {
      final overrides = <Override>[
        currentUserIdProvider.overrideWithValue(1),
        weeklyVolumeProvider.overrideWith(
          (ref) async => [
            VolumeData(weekLabel: 'S1', totalVolume: 12000),
            VolumeData(weekLabel: 'S2', totalVolume: 14500),
          ],
        ),
        muscleDistributionProvider.overrideWith(
          (ref) async => [
            MuscleDistribution(muscleGroup: 'CHEST', volume: 5200, percentage: 35),
            MuscleDistribution(muscleGroup: 'BACK', volume: 4800, percentage: 32),
            MuscleDistribution(muscleGroup: 'QUADS', volume: 4900, percentage: 33),
          ],
        ),
        personalRecordsProvider.overrideWith(
          (ref) async => [
            PersonalRecord(
              exerciseId: 1,
              exerciseName: 'Press Banca',
              muscleGroup: 'CHEST',
              best1RM: 112.5,
              maxWeight: 100.0,
              maxReps: 4,
              verified: true,
              bestFormScore: 94,
            ),
          ],
        ),
        weeklySummaryProvider.overrideWith(
          (ref) async => WeeklySummary(
            totalWorkouts: 4,
            totalVolume: 24500,
            volumeChangePercent: 11.0,
            currentStreak: 5,
            newPRs: const [],
          ),
        ),
        trainingHeatmapProvider.overrideWith(
          (ref) async => const TrainingHeatmap(
            weeks: 16,
            totalWorkouts: 28,
            activeDays: 24,
            longestStreakInWindow: 6,
            totalVolumeKg: 145000,
            days: [
              HeatmapDay(date: '2026-12-04', workouts: 1, sets: 18, volumeKg: 8200, intensityLevel: 3),
            ],
          ),
        ),
        strengthStandardsProvider.overrideWith((ref) async => const StrengthStandards()),
      ];

      await _pumpScreen(
        tester,
        const StatsScreen(),
        disableAnimations: false,
        overrides: overrides,
      );
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.text('Press Banca'));
      expect(find.text('Press Banca'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('BrandTheme custom colors wire directly into ReceptionKioskScreen banner & B2bDashboardScreen ExportSheet', (tester) async {
      final org = _org(
        id: 10,
        orgType: 'CORPORATE',
        brandColor: '#E11D48',
        secondaryColor: '#10B981',
      );
      final expectedBrand = BrandTheme.fromColors(
        primary: const Color(0xFFE11D48),
        secondary: const Color(0xFF10B981),
        isWhiteLabeled: true,
      );
      final spyOrgRepo = _SpyOrganizationRepository()
        ..nextCheckInResult = const CheckInResult(
          accessGranted: true,
          action: 'CHECK_IN',
          message: 'Bienvenido al club',
          memberUserId: 2,
          memberName: 'Carlos Socio',
          planName: 'Plan VIP',
          membershipStatus: 'ACTIVE',
          method: 'QR',
          currentOccupancy: 6,
          maxCapacity: 80,
          occupancyPercent: 8,
        );

      await _pumpScreen(
        tester,
        const ReceptionKioskScreen(orgId: 10),
        size: const Size(1200, 900),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          webSocketServiceProvider.overrideWith((ref) => _TestWsService(ref)),
          organizationRepositoryProvider.overrideWithValue(spyOrgRepo),
          organizationDetailProvider(10).overrideWith(
            (ref) async => OrganizationDetail(
              organization: org,
              occupancyPercent: 8,
              checkInsToday: 6,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
          b2bDashboardProvider(10).overrideWith((ref) async => B2bDashboard(
                organization: org,
                totalMembers: 1,
                activeMembers: 1,
                trialMembers: 0,
                expiredMembers: 0,
                estimatedMrrEur: 49,
                mrrAtRiskEur: 0,
                saasPlanMonthlyEur: 249,
                liveOccupancy: 6,
                occupancyPercent: 8,
                checkInsToday: 6,
                checkInsLast7Days: 30,
                retentionRatePct: 95,
                activeParticipationPct: 80,
                atRiskCount: 0,
                members: const [],
                atRiskMembers: const [],
                recentCheckIns: const [],
                departments: const [],
                peakHours: const [],
              )),
        ],
      );
      await tester.pumpAndSettle();

      // Trigger check-in and verify custom brand colors on decision banner badges
      await tester.enterText(
        find.widgetWithText(TextField, 'CGPASS:... o código de pase (Enter para fichar)'),
        'CGPASS:10:CARLOS',
      );
      await tester.tap(find.text('Registrar entrada'));
      await tester.pumpAndSettle();

      expect(find.text('ACCESO CONCEDIDO'), findsOneWidget);
      final planText = tester.widget<Text>(find.text('Plan VIP'));
      expect(planText.style?.color, isNot(AppTheme.primary));
      await _unmountScreen(tester);

      // Verify B2bDashboardScreen ExportSheet uses scoped BrandTheme on icons
      final dash = B2bDashboard(
        organization: org,
        totalMembers: 10,
        activeMembers: 8,
        trialMembers: 1,
        expiredMembers: 1,
        estimatedMrrEur: 490,
        mrrAtRiskEur: 49,
        saasPlanMonthlyEur: 249,
        liveOccupancy: 12,
        occupancyPercent: 15,
        checkInsToday: 14,
        checkInsLast7Days: 80,
        retentionRatePct: 92,
        activeParticipationPct: 80,
        atRiskCount: 1,
        members: const [],
        atRiskMembers: const [],
        recentCheckIns: const [],
        departments: const [],
        peakHours: const [],
      );
      await _pumpScreen(
        tester,
        const B2bDashboardScreen(orgId: 10),
        size: const Size(1200, 900),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          b2bDashboardProvider(10).overrideWith((ref) async => dash),
          organizationDetailProvider(10).overrideWith(
            (ref) async => OrganizationDetail(
              organization: org,
              occupancyPercent: 15,
              checkInsToday: 14,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
          hrDashboardProvider(10).overrideWith((ref) => Completer<HrDashboard>().future),
          orgChallengesProvider(10).overrideWith((ref) async => const []),
          coachingAnalyticsProvider(10).overrideWith((ref) => Completer<CoachingAnalytics>().future),
          coachingTemplatesProvider(10).overrideWith((ref) async => const []),
          coachingRosterProvider.overrideWith((ref, _) => Completer<CoachingRoster>().future),
        ],
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Exportar informe ejecutivo'));
      await tester.pumpAndSettle();

      final printIcon = tester.widget<Icon>(
        find.descendant(
          of: find.widgetWithText(ListTile, 'Informe Ejecutivo Imprimible (HTML)'),
          matching: find.byIcon(Icons.print_rounded),
        ),
      );
      expect(printIcon.color, expectedBrand.primary);
      final qrIcon = tester.widget<Icon>(
        find.descendant(
          of: find.widgetWithText(ListTile, 'Póster QR A4 para pared del club'),
          matching: find.byIcon(Icons.qr_code_2_rounded),
        ),
      );
      expect(qrIcon.color, expectedBrand.secondary);
      final hrIcon = tester.widget<Icon>(
        find.descendant(
          of: find.widgetWithText(ListTile, 'Informe Bienestar RRHH (CSV RGPD)'),
          matching: find.byIcon(Icons.health_and_safety_rounded),
        ),
      );
      expect(hrIcon.color, expectedBrand.secondary);
      expect(tester.takeException(), isNull);
    });
  });
}
