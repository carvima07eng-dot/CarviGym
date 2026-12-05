import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:carvigym/config/theme.dart';
import 'package:carvigym/models/boss.dart';
import 'package:carvigym/models/coaching.dart';
import 'package:carvigym/models/exercise.dart';
import 'package:carvigym/models/gamification.dart';
import 'package:carvigym/models/organization.dart';
import 'package:carvigym/models/recovery.dart';
import 'package:carvigym/models/routine.dart';
import 'package:carvigym/models/stats.dart';
import 'package:carvigym/models/wellness.dart';
import 'package:carvigym/models/workout.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/providers/coaching_provider.dart';
import 'package:carvigym/providers/exercise_provider.dart';
import 'package:carvigym/providers/gamification_provider.dart';
import 'package:carvigym/providers/organization_provider.dart';
import 'package:carvigym/providers/routine_provider.dart';
import 'package:carvigym/repositories/coaching_repository.dart';
import 'package:carvigym/repositories/organization_repository.dart';
import 'package:carvigym/screens/club/b2b_dashboard_screen.dart';
import 'package:carvigym/screens/club/client_dossier_screen.dart';
import 'package:carvigym/screens/club/club_hub_screen.dart';
import 'package:carvigym/screens/club/gym_wallboard_screen.dart';
import 'package:carvigym/screens/club/reception_kiosk_screen.dart';
import 'package:carvigym/services/report_exporter.dart';
import 'package:carvigym/services/websocket_service.dart';
import 'package:carvigym/widgets/club/member_pass_sheet.dart';
import 'package:dio/dio.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:stomp_dart_client/stomp_dart_client.dart';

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

class _FakeOrgRepo extends OrganizationRepository {
  _FakeOrgRepo() : super(Dio());

  int joinPublicCalls = 0;
  int createQuoteCalls = 0;
  int createOrgCalls = 0;
  double? lastCreatedOrgFee;
  int createClassCalls = 0;
  int? lastClassDuration;
  int removeMemberCalls = 0;
  int transferOwnershipCalls = 0;
  bool? lastGdprShare;
  bool failExportWithPlanUpgrade = false;
  CheckInResult? nextCheckInResult;
  CheckInResult? nextCheckOutResult;
  double? lastSavedHrDailyCost;

  @override
  Future<OrganizationSummary> createOrganization({
    required String name,
    required String orgType,
    String? tagline,
    String? description,
    String? city,
    String? address,
    String? siteLabel,
    String? brandColor,
    String? secondaryColor,
    String subscriptionTier = 'PRO',
    String? billingCycle,
    String? billingEmail,
    String? defaultDepartments,
    int maxCapacity = 80,
    double monthlyFeeEur = 49.0,
    bool? isPublicDirectory,
    bool? requireJoinApproval,
    bool? seedStarterContent,
  }) async {
    createOrgCalls++;
    lastCreatedOrgFee = monthlyFeeEur;
    return OrganizationSummary.fromJson({
      'id': 77,
      'name': name,
      'slug': 'created-club',
      'orgType': orgType,
      'inviteCode': 'GYM-77',
      'maxCapacity': maxCapacity,
      'monthlyFeeEur': monthlyFeeEur,
      'myRole': 'OWNER',
      'myMembershipStatus': 'ACTIVE',
    });
  }

  @override
  Future<GymClassItem> createClass(
    int orgId, {
    required String title,
    String? description,
    required String category,
    required String coachName,
    int? coachUserId,
    String? room,
    required DateTime startTime,
    int durationMinutes = 50,
    int capacity = 20,
  }) async {
    createClassCalls++;
    lastClassDuration = durationMinutes;
    return GymClassItem(
      id: 501,
      title: title,
      category: category,
      coachName: coachName,
      room: room,
      startTime: startTime,
      durationMinutes: durationMinutes,
      capacity: capacity,
      confirmedCount: 0,
      waitlistCount: 0,
      full: false,
    );
  }

  @override
  Future<void> removeMember(int orgId, int memberUserId) async {
    removeMemberCalls++;
  }

  @override
  Future<OrganizationSummary> transferOwnership(int orgId, int newOwnerUserId) async {
    transferOwnershipCalls++;
    return OrganizationSummary.fromJson({
      'id': orgId,
      'name': 'Solar Fitness Club',
      'slug': 'solar-fitness',
      'orgType': 'GYM',
      'inviteCode': 'GYM-SOLAR',
      'myRole': 'ADMIN',
    });
  }

  @override
  Future<List<DepartmentChallengeStanding>> getChallengeDepartmentLeaderboard(
    int orgId,
    int challengeId,
  ) async =>
      const [
        DepartmentChallengeStanding(
          position: 1,
          department: 'Ingeniería',
          participants: 18,
          totalScore: 215000,
          averageScorePerParticipant: 11944.4,
        ),
        DepartmentChallengeStanding(
          position: 2,
          department: 'Producto',
          participants: 12,
          totalScore: 126000,
          averageScorePerParticipant: 10500.0,
        ),
      ];

  @override
  Future<OrganizationSummary> joinPublicOrganization(int orgId, {String? department}) async {
    joinPublicCalls++;
    return OrganizationSummary.fromJson({
      'id': orgId,
      'name': 'Public Club',
      'slug': 'public-club',
      'orgType': 'GYM',
      'inviteCode': '',
      'myRole': 'MEMBER',
      'myMembershipStatus': 'ACTIVE',
    });
  }

  @override
  Future<QuoteRequest> createQuote({
    int? organizationId,
    required String orgType,
    required String requestedTier,
    String billingCycle = 'ANNUAL',
    required int estimatedSeats,
    int locationsCount = 1,
    required String companyName,
    required String contactName,
    required String contactEmail,
    String? notes,
  }) async {
    createQuoteCalls++;
    return QuoteRequest(
      id: 42,
      orgType: orgType,
      requestedTier: requestedTier,
      billingCycle: billingCycle,
      estimatedSeats: estimatedSeats,
      locationsCount: locationsCount,
      companyName: companyName,
      contactName: contactName,
      contactEmail: contactEmail,
      estimatedMonthlyEur: 249,
      estimatedAnnualEur: 2490,
      status: 'NEW',
    );
  }

  @override
  Future<OrganizationMemberItem> updateMyMembership(
    int orgId, {
    String? department,
    bool? shareWellnessAggregate,
    bool? shareWellnessWithCoach,
  }) async {
    lastGdprShare = shareWellnessAggregate;
    return OrganizationMemberItem.fromJson({
      'userId': 1,
      'username': 'ana',
      'displayName': 'Ana',
      'role': 'MEMBER',
      'membershipStatus': 'ACTIVE',
      'department': department ?? 'Ingeniería',
      'shareWellnessAggregate': shareWellnessAggregate ?? false,
      'shareWellnessWithCoach': shareWellnessWithCoach ?? false,
    });
  }

  @override
  Future<CheckInResult> checkIn(
    int orgId, {
    String? passCode,
    int? memberUserId,
    String? method,
  }) async {
    return nextCheckInResult ??
        const CheckInResult(
          accessGranted: true,
          action: 'CHECK_IN',
          message: 'Bienvenido a Titan Arena',
          memberUserId: 2,
          memberName: 'Laura Méndez',
          planName: 'Plan VIP',
          membershipStatus: 'ACTIVE',
          method: 'KIOSK',
          currentOccupancy: 19,
          maxCapacity: 80,
          occupancyPercent: 24,
          currentStreak: 14,
          churnAlert: 'Llevaba 8 días sin venir — ¡salúdala!',
        );
  }

  @override
  Future<CheckInResult> checkOut(
    int orgId, {
    String? passCode,
    int? memberUserId,
    String? method,
  }) async {
    return nextCheckOutResult ??
        const CheckInResult(
          accessGranted: true,
          action: 'CHECK_OUT',
          message: 'Salida registrada correctamente',
          memberUserId: 2,
          memberName: 'Laura Méndez',
          planName: 'Plan VIP',
          membershipStatus: 'ACTIVE',
          method: 'KIOSK',
          currentOccupancy: 17,
          maxCapacity: 80,
          occupancyPercent: 21,
        );
  }

  @override
  Future<String> exportKpiCsv(int orgId) async {
    if (failExportWithPlanUpgrade) {
      throw DioException(
        requestOptions: RequestOptions(path: '/organizations/$orgId/export/kpi.csv'),
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: RequestOptions(path: '/organizations/$orgId/export/kpi.csv'),
          statusCode: 403,
          data: {
            'code': 'PLAN_UPGRADE_REQUIRED',
            'error': 'La exportación ejecutiva requiere Plan Pro o superior.',
            'feature': 'EXECUTIVE_EXPORT',
            'requiredTier': 'PRO',
          },
        ),
      );
    }
    return 'metric,value\nmrr,8450\n';
  }

  @override
  Future<HrDashboard> updateHrSettings(
    int orgId, {
    double? hrDailyAbsenteeismCostEur,
    double? hrBaselineAbsenteeismDays,
    String? defaultDepartments,
    bool? requireJoinApproval,
    String? tagline,
    String? billingEmail,
  }) async {
    lastSavedHrDailyCost = hrDailyAbsenteeismCostEur;
    return HrDashboard.fromJson({'organizationId': orgId, 'organizationName': 'Corp'});
  }
}

class _FakeCoachingRepo extends CoachingRepository {
  _FakeCoachingRepo() : super(Dio());

  double? lastWeightKg;
  int? lastCalories;
  String? lastNoteContent;
  bool? lastNotePinned;
  Map<String, dynamic>? lastCreatedTemplate;

  @override
  Future<Routine> createTemplate(int orgId, Map<String, dynamic> data) async {
    lastCreatedTemplate = data;
    return Routine(
      id: 333,
      creatorId: 1,
      creatorUsername: 'coach',
      name: data['name']?.toString() ?? 'Plantilla',
      isClubTemplate: true,
    );
  }

  @override
  Future<ClientDossier> updateClientGoals(
    int orgId,
    int clientUserId, {
    int? targetWorkoutsPerWeek,
    double? targetWeightKg,
    int? targetCalories,
    int? targetProteinG,
    String? bodyGoalSummary,
    String? goalTargetDate,
    Set<String>? clearFields,
  }) async {
    lastWeightKg = targetWeightKg;
    lastCalories = targetCalories;
    return ClientDossier.fromJson({
      'organizationId': orgId,
      'userId': clientUserId,
      'username': 'sofia',
      'displayName': 'Sofía López',
      'membershipStatus': 'ACTIVE',
      'targetWeightKg': targetWeightKg,
      'targetCalories': targetCalories,
    });
  }

  @override
  Future<CoachingNote> createNote(
    int orgId, {
    required int clientUserId,
    String category = 'GENERAL',
    String visibility = 'STAFF_ONLY',
    required String content,
    bool pinned = false,
    int? relatedWorkoutId,
  }) async {
    lastNoteContent = content;
    lastNotePinned = pinned;
    return CoachingNote(
      id: 99,
      organizationId: orgId,
      clientUserId: clientUserId,
      clientName: 'Sofía López',
      authorUserId: 1,
      authorName: 'Coach Ana',
      category: category,
      visibility: visibility,
      content: content,
      pinned: pinned,
    );
  }
}

B2bDashboard _sampleGymDashboard({String myRole = 'OWNER', String brandColor = '#FFC53D'}) =>
    B2bDashboard.fromJson({
      'organization': {
        'id': 2,
        'name': 'Solar Fitness Club',
        'slug': 'solar-fitness',
        'orgType': 'GYM',
        'inviteCode': 'GYM-SOLAR',
        'tagline': 'Entrena al máximo nivel',
        'brandColor': brandColor,
        'secondaryColor': '#22D39B',
        'subscriptionTier': 'PRO',
        'effectiveSubscriptionTier': 'PRO',
        'billingCycle': 'ANNUAL',
        'maxMembers': 500,
        'maxStaffSeats': 15,
        'maxCapacity': 80,
        'monthlyFeeEur': 55.50,
        'memberCount': 120,
        'currentOccupancy': 28,
        'myRole': myRole,
      },
      'totalMembers': 3,
      'activeMembers': 2,
      'trialMembers': 0,
      'expiredMembers': 1,
      'estimatedMrrEur': 8450.0,
      'mrrAtRiskEur': 660.0,
      'saasPlanMonthlyEur': 249.0,
      'liveOccupancy': 28,
      'occupancyPercent': 35,
      'checkInsToday': 52,
      'checkInsLast7Days': 310,
      'retentionRatePct': 93.0,
      'activeParticipationPct': 81.0,
      'avgVerifiedFormScore': 92,
      'atRiskCount': 1,
      'activeMemberSeats': 120,
      'maxMemberSeats': 500,
      'activeStaffSeats': 4,
      'maxStaffSeats': 15,
      'members': [
        {
          'userId': 10,
          'username': 'luis',
          'displayName': 'Luis Pérez',
          'role': 'MEMBER',
          'membershipStatus': 'ACTIVE',
          'planName': 'Plan Ilimitado',
          'monthlyPriceEur': 55.50,
          'passToken': 'TOK10',
          'sessionsLast30Days': 1,
          'checkInsLast30Days': 1,
          'daysInactive': 14,
          'churnRiskScore': 76,
          'churnRiskLevel': 'HIGH',
          'churnReason': 'Inactivo hace 14 días',
        },
        {
          'userId': 11,
          'username': 'marta',
          'displayName': 'Marta Gil',
          'role': 'MEMBER',
          'membershipStatus': 'EXPIRED',
          'planName': 'Plan Mañanas',
          'monthlyPriceEur': 39.00,
          'passToken': 'TOK11',
          'sessionsLast30Days': 0,
          'checkInsLast30Days': 0,
          'daysInactive': 22,
          'churnRiskScore': 92,
          'churnRiskLevel': 'CRITICAL',
          'churnReason': 'Cuota vencida',
        },
      ],
      'atRiskMembers': [],
      'recentCheckIns': [
        {
          'id': 1,
          'userId': 10,
          'memberName': 'Luis Pérez',
          'method': 'SELF',
          'checkedInAt': DateTime.now().subtract(const Duration(minutes: 25)).toIso8601String(),
          'checkedOutAt': null,
        },
      ],
      'departments': [],
      'peakHours': [
        {'hour': 8, 'label': '08:00', 'checkIns': 14},
        {'hour': 13, 'label': '13:00', 'checkIns': 9},
        {'hour': 19, 'label': '19:00', 'checkIns': 26},
      ],
    });

void main() {
  setUpAll(() async {
    await _loadFonts();
    await initializeDateFormatting('es');
  });

  group('1. ClubHubScreen flagship showcase, ROI, quote, public join & MemberPassSheet (360x640 @ 1.25x)', () {
    testWidgets('Dual Gym/HR ROI, 3 demo sandboxes, public join & quote validation without overflow',
        (tester) async {
      final fakeRepo = _FakeOrgRepo();
      final joinedOrg = OrganizationSummary.fromJson({
        'id': 50,
        'name': 'Club Ya Unido',
        'slug': 'ya-unido',
        'orgType': 'GYM',
        'inviteCode': '',
        'city': 'Sevilla',
        'memberCount': 32,
        'myRole': 'MEMBER',
      });
      final publicOpenOrg = OrganizationSummary.fromJson({
        'id': 51,
        'name': 'Studio Público Abierto',
        'slug': 'studio-publico',
        'orgType': 'STUDIO',
        'inviteCode': '', // Hidden by backend for non-staff -> must call joinPublicOrganization!
        'city': 'Valencia',
        'memberCount': 18,
        'myRole': null,
      });

      await _pumpViewport(
        tester,
        const ClubHubScreen(),
        overrides: [
          organizationRepositoryProvider.overrideWithValue(fakeRepo),
          myOrganizationsProvider.overrideWith((ref) async => const []),
          orgDirectoryProvider.overrideWith((ref) async => [joinedOrg, publicOpenOrg]),
          clubPlansProvider.overrideWith((ref) async => const []),
        ],
      );

      expect(find.text('CarviGym Clubs & B2B'), findsOneWidget);
      expect(find.text('Demo Club Pro'), findsOneWidget);
      expect(find.text('Demo Empresa RRHH'), findsOneWidget);
      expect(find.text('Demo Estudio PT'), findsOneWidget);

      // Scroll to Dual ROI calculator & switch to Corporate HR mode
      await tester.drag(find.byType(ListView).first, const Offset(0, -450));
      await tester.pumpAndSettle();
      expect(find.text('Modo Gimnasio (Retención)'), findsOneWidget);
      expect(find.text('Modo Empresa RRHH (Absentismo & Bienestar)'), findsOneWidget);
      expect(find.textContaining('bajas evitadas/mes'), findsOneWidget);

      await tester.tap(find.text('Modo Empresa RRHH (Absentismo & Bienestar)'));
      await tester.pumpAndSettle();
      expect(find.text('AHORRO ANUAL RRHH'), findsOneWidget);
      expect(find.text('RETORNO BIENESTAR'), findsOneWidget);

      // Open Quote Request sheet, verify inline validation error on empty submit, then submit valid quote
      await tester.ensureVisible(find.text('Solicitar presupuesto con este cálculo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Solicitar presupuesto con este cálculo'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Enviar solicitud de presupuesto'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enviar solicitud de presupuesto'));
      await tester.pumpAndSettle();
      expect(find.text('Indica el nombre de tu empresa o club'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Empresa o Gimnasio'), 'Titan Corp');
      await tester.enterText(find.widgetWithText(TextField, 'Tu nombre'), 'Ana');
      await tester.enterText(find.widgetWithText(TextField, 'Email profesional'), 'ana@titan.es');
      await tester.ensureVisible(find.text('Enviar solicitud de presupuesto'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enviar solicitud de presupuesto'));
      await tester.pumpAndSettle();
      expect(fakeRepo.createQuoteCalls, 1);

      // Scroll to Public Directory -> verify 'Ya eres miembro' vs 'Unirme' calling joinPublicOrganization
      await tester.scrollUntilVisible(
        find.text('Unirme'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Ya eres miembro'), findsOneWidget);
      expect(find.text('Unirme'), findsOneWidget);

      await tester.ensureVisible(find.text('Unirme'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unirme'));
      await tester.pumpAndSettle();
      expect(fakeRepo.joinPublicCalls, 1);

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });

    testWidgets('Active Corporate Club shows MyCoachingPlan, GDPR toggle, Dept Leaderboard & opens MemberPassSheet',
        (tester) async {
      final fakeRepo = _FakeOrgRepo();
      final corpOrg = OrganizationSummary.fromJson({
        'id': 7,
        'name': 'NovaTech Wellness Corp',
        'slug': 'novatech',
        'orgType': 'CORPORATE',
        'inviteCode': '',
        'tagline': 'Energía y salud para todo el equipo',
        'brandColor': '#22D39B',
        'secondaryColor': '#00D9FF',
        'subscriptionTier': 'ENTERPRISE',
        'maxCapacity': 200,
        'memberCount': 95,
        'currentOccupancy': 24,
        'myRole': 'MEMBER',
        'myMembershipStatus': 'ACTIVE',
        'myPlanName': 'Plan Corporativo Total',
        'myDepartment': 'Ingeniería',
        'myShareWellnessAggregate': false,
        'myPassToken': 'CORPTOKEN99',
        'myQrPayload': 'CGPASS:CORP-NOVA:CORPTOKEN99',
      });
      final detail = OrganizationDetail(
        organization: corpOrg,
        occupancyPercent: 12,
        checkInsToday: 34,
        upcomingClasses: [
          GymClassItem(
            id: 1,
            title: 'Movilidad Espalda Sana',
            category: 'WELLNESS',
            coachName: 'Coach Elena',
            room: 'Sala Bienestar Planta 4 Edificio Norte',
            startTime: DateTime.now().add(const Duration(hours: 2)),
            durationMinutes: 40,
            capacity: 15,
            confirmedCount: 15,
            waitlistCount: 2,
            myBookingStatus: 'WAITLISTED',
            full: true,
          ),
        ],
        announcements: const [],
        leaderboard: const [],
        myCoachingPlan: MyCoachingPlan.fromJson({
          'organizationId': 7,
          'coachUserId': 3,
          'coachName': 'Coach Elena',
          'coachSpecialty': 'Bienestar y Ergonomía',
          'targetWorkoutsPerWeek': 3,
          'targetCalories': 2200,
          'assignedRoutines': [
            {
              'routine': {
                'id': 88,
                'creatorId': 3,
                'creatorUsername': 'elena',
                'name': 'Core & Espalda 3D',
                'exercises': [],
              },
              'targetDaysPerWeek': 3,
              'completedThisWeek': 2,
              'completedLast30d': 10,
              'weeklyAdherencePct': 67,
            },
          ],
          'sharedNotes': [
            {
              'id': 1,
              'organizationId': 7,
              'clientUserId': 1,
              'clientName': 'Ana',
              'authorUserId': 3,
              'authorName': 'Elena',
              'category': 'TECHNIQUE',
              'visibility': 'SHARED_WITH_CLIENT',
              'content': 'Excelente postura torácica esta semana.',
            },
          ],
        }),
      );

      await _pumpViewport(
        tester,
        const ClubHubScreen(),
        overrides: [
          organizationRepositoryProvider.overrideWithValue(fakeRepo),
          myOrganizationsProvider.overrideWith((ref) async => [corpOrg]),
          organizationDetailProvider.overrideWith((ref, id) async => detail),
          departmentLeaderboardProvider.overrideWith(
            (ref, id) async => const [
              DepartmentStat(
                department: 'Ingeniería',
                members: 30,
                activeMembers: 25,
                totalWorkouts30d: 140,
                participationPct: 83.3,
              ),
            ],
          ),
          orgChallengesProvider.overrideWith(
            (ref, id) async => [
              Challenge(
                id: 5,
                title: 'Reto 100k Pasos',
                description: 'Competición por departamentos',
                type: 'MONTHLY',
                scope: 'ORG',
                teamMode: 'DEPARTMENT',
                participantCount: 44,
                rewardXp: 250,
              ),
            ],
          ),
        ],
      );

      expect(find.text('NovaTech Wellness Corp'), findsWidgets);
      // Zero English enum leaks on QR card!
      expect(find.text('Activo'), findsOneWidget);
      expect(find.text('Empleado'), findsOneWidget);
      expect(find.text('ACTIVE'), findsNothing);
      expect(find.text('MEMBER'), findsNothing);

      // Tap expand QR pass button -> opens MemberPassSheet
      await tester.ensureVisible(find.byIcon(Icons.open_in_full_rounded));
      await tester.tap(find.byIcon(Icons.open_in_full_rounded));
      await tester.pumpAndSettle();

      expect(find.text('PASE DIGITAL WALLET'), findsOneWidget);
      expect(find.text('CORPTOKEN99'), findsOneWidget);
      expect(find.byType(QrImageView), findsWidgets);

      // Close MemberPassSheet
      await tester.tap(find.byTooltip('Cerrar pase'));
      await tester.pumpAndSettle();

      // Scroll down to verify MyCoachingPlan, GDPR toggle, Department Leaderboard & Org Challenges
      await tester.drag(find.byType(ListView).first, const Offset(0, -450));
      await tester.pumpAndSettle();
      expect(find.text('Mi Entrenador & Plan'), findsOneWidget);
      expect(find.text('Coach Elena'), findsOneWidget);
      expect(find.text('Core & Espalda 3D'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Compartir bienestar agregado con RRHH (RGPD)'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Compartir bienestar agregado con RRHH (RGPD)'), findsOneWidget);

      // Toggle GDPR switch
      await tester.ensureVisible(find.byType(Switch).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(fakeRepo.lastGdprShare, isTrue);

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });
  });

  group('2. B2bDashboardScreen GYM, CORPORATE, COACH RBAC, Coaching CRM & 403 Upgrade (360x640 @ 1.25x)', () {
    testWidgets('GYM OWNER renders 5 tabs, fl_chart, Coaching CRM, White-Label & handles 403 PLAN_UPGRADE_REQUIRED',
        (tester) async {
      final fakeRepo = _FakeOrgRepo()..failExportWithPlanUpgrade = true;
      final dash = _sampleGymDashboard(myRole: 'OWNER', brandColor: '#FFC53D');

      await _pumpViewport(
        tester,
        const B2bDashboardScreen(orgId: 2),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          organizationRepositoryProvider.overrideWithValue(fakeRepo),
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
          clubPlansProvider.overrideWith((ref) async => const []),
          orgQuotesProvider.overrideWith((ref, id) async => const []),
          coachingAnalyticsProvider.overrideWith(
            (ref, id) async => const CoachingAnalytics(
              organizationId: 2,
              coachedMemberCount: 18,
              uncoachedMemberCount: 40,
              coachedRetentionPct: 94,
              uncoachedRetentionPct: 76,
              retentionLiftPct: 18,
              coachedAvgWorkouts30d: 12.4,
              uncoachedAvgWorkouts30d: 6.1,
              trainers: [
                TrainerUtilization(
                  coachUserId: 5,
                  coachName: 'Coach Sara',
                  specialty: 'Hipertrofia',
                  assignedClients: 14,
                  capacity: 20,
                  utilizationPct: 70,
                  avgClientWorkouts30d: 12.4,
                  atRiskClients: 1,
                  notesLast30d: 24,
                  nudgesLast30d: 19,
                ),
              ],
            ),
          ),
          coachingTemplatesProvider.overrideWith(
            (ref, id) async => [
              Routine(
                id: 90,
                creatorId: 5,
                creatorUsername: 'sara',
                name: 'Fuerza Base 4D',
                isClubTemplate: true,
              ),
            ],
          ),
          coachingRosterProvider.overrideWith(
            (ref, p) async => const CoachingRoster(
              organizationId: 2,
              coaches: [
                CoachSummary(
                  userId: 5,
                  username: 'sara',
                  displayName: 'Coach Sara',
                  role: 'COACH',
                  specialty: 'Hipertrofia',
                  capacity: 20,
                  assignedClients: 14,
                  utilizationPct: 70,
                ),
              ],
              clients: [
                ClientRosterCard(
                  userId: 10,
                  username: 'luis',
                  displayName: 'Luis Pérez',
                  membershipStatus: 'ACTIVE',
                  assignedCoachUserId: 5,
                  assignedCoachName: 'Coach Sara',
                  targetWorkoutsPerWeek: 4,
                  workoutsThisWeek: 3,
                  workoutsLast30d: 11,
                  weeklyAdherencePct: 75,
                  latestReadinessScore: 82,
                  pinnedNotesCount: 2,
                  activeAssignedRoutineName: 'Fuerza Base 4D',
                  churnRiskLevel: 'LOW',
                  churnRiskScore: 18,
                ),
              ],
            ),
          ),
        ],
      );

      // Tab 1: Overview with fl_chart BarChart & PieChart
      expect(find.text('8450 €'), findsOneWidget);
      expect(find.byType(BarChart), findsOneWidget);
      await tester.drag(find.byType(ListView).first, const Offset(0, -420));
      await tester.pumpAndSettle();
      expect(find.byType(PieChart), findsOneWidget);

      // Export modal -> trigger 403 PLAN_UPGRADE_REQUIRED dialog!
      await tester.tap(find.byTooltip('Exportar informe ejecutivo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('KPIs y Roster (CSV)'));
      await tester.pumpAndSettle();
      expect(find.text('Requiere Plan Pro'), findsOneWidget);
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();

      // Tab 2: Retention Radar localized (zero raw HIGH/CRITICAL/ACTIVE)
      await tester.tap(find.text('Retención IA'));
      await tester.pumpAndSettle();
      expect(find.text('Luis Pérez (@luis)'), findsOneWidget);
      expect(find.textContaining('Alto (76)'), findsOneWidget);
      expect(find.textContaining('HIGH'), findsNothing);
      expect(find.text('Cuota / Rol'), findsWidgets);

      // Tab 4: White-Label Branding Studio (ensureVisible scrolls horizontal TabBar on 360px!)
      await tester.ensureVisible(find.text('Licencia SaaS'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Licencia SaaS'));
      await tester.pumpAndSettle();
      expect(find.text('PLAN PRO'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Subir logo del club (PNG/JPG)'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.text('White-Label Branding Studio'), findsOneWidget);
      expect(find.text('Subir logo del club (PNG/JPG)'), findsOneWidget);

      // Tab 5: Coaching CRM
      await tester.ensureVisible(find.text('Coaching CRM'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Coaching CRM'));
      await tester.pumpAndSettle();
      expect(find.text('COACHING CRM · IMPACTO EN RETENCIÓN'), findsOneWidget);
      expect(find.text('+18%'), findsOneWidget);
      expect(find.text('Coach Sara'), findsOneWidget);
      expect(find.text('Fuerza Base 4D'), findsWidgets);

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });

    testWidgets('CORPORATE org shows HR Wellbeing & ROI with k-anonymity badge and ZERO gym MRR leak',
        (tester) async {
      final fakeRepo = _FakeOrgRepo();
      final corpDash = B2bDashboard.fromJson({
        'organization': {
          'id': 9,
          'name': 'Iberia Tech Wellness',
          'slug': 'iberia-tech',
          'orgType': 'CORPORATE',
          'inviteCode': 'CORP-IB',
          'brandColor': '#00B4D8',
          'secondaryColor': '#22D39B',
          'subscriptionTier': 'ENTERPRISE',
          'maxMembers': 5000,
          'maxCapacity': 300,
          'memberCount': 80,
          'currentOccupancy': 14,
          'myRole': 'OWNER',
        },
        'totalMembers': 80,
        'activeMembers': 72,
        'trialMembers': 0,
        'expiredMembers': 8,
        'estimatedMrrEur': 0.0,
        'mrrAtRiskEur': 0.0,
        'saasPlanMonthlyEur': 599.0,
        'liveOccupancy': 14,
        'occupancyPercent': 5,
        'checkInsToday': 29,
        'checkInsLast7Days': 185,
        'retentionRatePct': 90.0,
        'activeParticipationPct': 78.0,
        'atRiskCount': 0,
        'members': [],
        'atRiskMembers': [],
        'recentCheckIns': [],
        'departments': [],
        'peakHours': [],
      });
      final hr = HrDashboard.fromJson({
        'organizationId': 9,
        'organizationName': 'Iberia Tech Wellness',
        'kAnonymityThreshold': 5,
        'totalEmployees': 80,
        'activeEmployees14d': 62,
        'activeParticipationPct': 77.5,
        'optedInEmployees': 48,
        'optInRatePct': 60.0,
        'optedInWithWellbeingLogs30d': 40,
        'orgWellbeingSuppressed': false,
        'avgSleepHours': 7.3,
        'avgReadinessScore': 81.0,
        'burnoutRiskPct': 14.0,
        'totalSteps30d': 18000000,
        'avgDailySteps': 8400.0,
        'departments': [
          {
            'department': 'Legal',
            'totalMembers': 3,
            'activeMembers14d': 2,
            'participationPct': 66.7,
            'optedInCount': 2,
            'wellbeingSampleSize': 2,
            'suppressed': true,
            'suppressionReason': 'k<5',
          },
          {
            'department': 'Ingeniería',
            'totalMembers': 35,
            'activeMembers14d': 29,
            'participationPct': 82.9,
            'optedInCount': 24,
            'wellbeingSampleSize': 21,
            'suppressed': false,
            'avgReadinessScore': 83.0,
            'avgSleepHours': 7.5,
            'burnoutRiskPct': 11.0,
          },
        ],
        'roi': {
          'coveredEmployees': 80,
          'dailyAbsenteeismCostEur': 190.0,
          'baselineAbsenteeismDaysPerEmployee': 9.5,
          'estimatedAbsenteeismReductionPct': 18.0,
          'estimatedDaysSavedPerYear': 136.8,
          'estimatedAnnualSavingsEur': 25992.0,
          'annualPlatformCostEur': 5990.0,
          'netAnnualValueEur': 20002.0,
          'roiMultiple': 4.34,
          'methodologyNote': 'Modelo RRHH',
        },
      });

      await _pumpViewport(
        tester,
        const B2bDashboardScreen(orgId: 9),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          organizationRepositoryProvider.overrideWithValue(fakeRepo),
          b2bDashboardProvider.overrideWith((ref, id) async => corpDash),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: corpDash.organization,
              occupancyPercent: 5,
              checkInsToday: 29,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
          hrDashboardProvider.overrideWith((ref, id) async => hr),
          orgChallengesProvider.overrideWith((ref, id) async => const []),
        ],
      );

      // Overview has ZERO gym MRR copy!
      expect(find.text('/ mes MRR estimado'), findsNothing);
      expect(find.text('BIENESTAR CORPORATIVO · PANEL RRHH'), findsOneWidget);

      // Tap Bienestar RRHH tab
      await tester.tap(find.text('Bienestar RRHH'));
      await tester.pumpAndSettle();
      expect(find.text('PRIVACIDAD RGPD · k ≥ 5 ANONIMATO'), findsOneWidget);
      expect(find.text('81/100'), findsOneWidget);
      expect(find.text('14%'), findsOneWidget);

      // Save HR ROI assumptions
      await tester.drag(find.byType(ListView).first, const Offset(0, -450));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar supuestos RRHH'));
      await tester.pumpAndSettle();
      expect(fakeRepo.lastSavedHrDailyCost, 190.0);

      // Verify suppressed Legal dept privacy lock
      await tester.drag(find.byType(ListView).first, const Offset(0, -450));
      await tester.pumpAndSettle();
      expect(find.text('Legal'), findsOneWidget);
      expect(find.textContaining('protegidas por RGPD'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });

    testWidgets('COACH role hides MRR hero, member pricing, role editing and White-Label billing controls',
        (tester) async {
      final coachDash = _sampleGymDashboard(myRole: 'COACH');

      await _pumpViewport(
        tester,
        const B2bDashboardScreen(orgId: 2),
        overrides: [
          currentUserIdProvider.overrideWithValue(99),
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
          clubPlansProvider.overrideWith((ref) async => const []),
          orgQuotesProvider.overrideWith((ref, id) async => const []),
        ],
      );

      // Overview hides MRR
      expect(find.text('PANEL OPERATIVO DE ENTRENADOR'), findsOneWidget);
      expect(find.text('8450 €'), findsNothing);
      expect(find.text('/ mes MRR estimado'), findsNothing);

      // Retention hides Cuota / Rol and MRR at risk
      await tester.tap(find.text('Retención IA'));
      await tester.pumpAndSettle();
      expect(find.text('Cuota / Rol'), findsNothing);
      expect(find.textContaining('€/mes en juego'), findsNothing);
      expect(find.textContaining('55.50 €'), findsNothing);

      // Licencia SaaS hides White-Label Studio & billing price
      await tester.ensureVisible(find.text('Licencia SaaS'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Licencia SaaS'));
      await tester.pumpAndSettle();
      expect(find.text('White-Label Branding Studio'), findsNothing);
      expect(find.text('Plan activo'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });
  });

  group('3. ReceptionKioskScreen granted/denied/check-out & EN SALA (360x640 @ 1.25x)', () {
    testWidgets('Displays giant Green granted banner, Red denied banner, and EN SALA check-out without overflow',
        (tester) async {
      final fakeRepo = _FakeOrgRepo();
      final dash = _sampleGymDashboard();

      await _pumpViewport(
        tester,
        const ReceptionKioskScreen(orgId: 2),
        overrides: [
          organizationRepositoryProvider.overrideWithValue(fakeRepo),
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
          b2bDashboardProvider.overrideWith((ref, id) async => dash),
        ],
      );

      // 1. Granted pass scan
      await tester.enterText(find.byType(TextField).first, 'CGPASS:GYM-SOLAR:TOK10');
      await tester.tap(find.text('Registrar entrada'));
      await tester.pumpAndSettle();
      expect(find.text('ACCESO CONCEDIDO'), findsOneWidget);
      expect(find.text('Laura Méndez'), findsOneWidget);
      expect(find.text('14 días racha'), findsOneWidget);
      expect(find.textContaining('salúdala'), findsOneWidget);

      // 2. Denied pass scan
      fakeRepo.nextCheckInResult = const CheckInResult(
        accessGranted: false,
        action: 'CHECK_IN',
        message: 'Cuota vencida desde hace 12 días',
        memberUserId: 11,
        memberName: 'Marta Gil',
        planName: 'Plan Mañanas',
        membershipStatus: 'EXPIRED',
        method: 'KIOSK',
        currentOccupancy: 28,
        maxCapacity: 80,
        occupancyPercent: 35,
      );
      await tester.enterText(find.byType(TextField).first, 'CGPASS:GYM-SOLAR:TOK11');
      await tester.tap(find.text('Registrar entrada'));
      await tester.pumpAndSettle();
      expect(find.text('ACCESO DENEGADO'), findsOneWidget);
      expect(find.text('Marta Gil'), findsWidgets);

      // 3. Check-out via EN SALA roster
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(find.text('EN SALA (1)'), findsOneWidget);
      await tester.tap(find.text('EN SALA (1)'));
      await tester.pumpAndSettle();
      // Tap Salida inside roster card
      await tester.tap(find.widgetWithText(OutlinedButton, 'Salida').last);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, 600));
      await tester.pumpAndSettle();
      expect(find.text('SALIDA REGISTRADA'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });
  });

  group('4. GymWallboardScreen 1440x900 TV & 360x640 mobile @ 1.25x', () {
    WallboardData sampleWallboard() => WallboardData(
          organizationId: 2,
          name: 'Titan Arena',
          tagline: 'Fuerza · Comunidad · IA',
          brandColor: '#7C5CFF',
          secondaryColor: '#00D9FF',
          joinQrPayload: 'CGJOIN:GYM-TITAN',
          liveOccupancy: 34,
          maxCapacity: 80,
          occupancyPercent: 43,
          checkInsToday: 91,
          leaderboardWindow: 'WEEKLY',
          leaderboard: const [
            ClubLeaderboardEntry(
              position: 1,
              userId: 1,
              username: 'carlos',
              displayName: 'Carlos Vega',
              workouts30d: 18,
              checkIns30d: 20,
              volume30d: 58400,
              avgFormScore: 95,
              me: false,
            ),
          ],
          upcomingClasses: [
            GymClassItem(
              id: 1,
              title: 'CrossTraining Élite',
              category: 'CROSS_TRAINING',
              coachName: 'Coach Dani',
              room: 'Box Principal',
              startTime: DateTime.now().add(const Duration(hours: 1)),
              durationMinutes: 50,
              capacity: 16,
              confirmedCount: 12,
              waitlistCount: 0,
              full: false,
            ),
          ],
          announcements: [
            ClubAnnouncement(
              id: 1,
              title: 'Competición Sábado 11:00',
              content: 'Inscripción gratuita para todos los socios en recepción.',
              category: 'EVENT',
              pinned: true,
              authorName: 'Dirección',
              createdAt: DateTime.now(),
            ),
          ],
          bossFight: BossWallboardData(
            bossId: 12,
            name: 'Titán de Hierro',
            title: 'Coloso de la Semana',
            theme: 'FIRE',
            currentHp: 0,
            maxHp: 50000,
            hpPercent: 0,
            defeated: true,
            clubTotalDamage: 50000,
            recentClubHits: const [
              BossHit(
                id: 1,
                bossId: 12,
                bossName: 'Titán de Hierro',
                bossCurrentHp: 0,
                bossMaxHp: 50000,
                bossDefeated: true,
                justDefeated: true,
                userId: 1,
                username: 'carlos',
                displayName: 'Carlos Vega',
                damage: 2400,
                critical: true,
                verifiedBonus: true,
                headline: '¡Golpe final verificado!',
              ),
            ],
          ),
        );

    testWidgets('Renders immersive 16:9 TV layout at 1440x900 without overflow or financial PII', (tester) async {
      final wb = sampleWallboard();
      await _pumpViewport(
        tester,
        const GymWallboardScreen(orgId: 2),
        logicalSize: const Size(1440, 900),
        textScale: 1.0,
        disableAnimations: true,
        overrides: [wallboardProvider.overrideWith((ref, id) async => wb)],
      );

      expect(find.text('TITAN ARENA'), findsOneWidget);
      expect(find.text('TITÁN DE HIERRO'), findsOneWidget);
      expect(find.text('¡DERROTADO!'), findsOneWidget);
      expect(find.text('Carlos Vega'), findsOneWidget);
      expect(find.text('CrossTraining Élite'), findsOneWidget);
      expect(find.text('ÚNETE AL CLUB'), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.text('Competición Sábado 11:00'), findsOneWidget);
      // Zero MRR / financial data on public TV
      expect(find.textContaining('MRR'), findsNothing);

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });

    testWidgets('Renders responsive mobile layout at 360x640 @ 1.25x without overflow', (tester) async {
      final wb = sampleWallboard();
      await _pumpViewport(
        tester,
        const GymWallboardScreen(orgId: 2),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [wallboardProvider.overrideWith((ref, id) async => wb)],
      );

      expect(find.text('TITAN ARENA'), findsOneWidget);
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -900));
      await tester.pump();
      expect(find.byType(QrImageView), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });
  });

  group('5. ClientDossierScreen & MemberPassSheet (360x640 @ 1.25x)', () {
    testWidgets('ClientDossierScreen renders full 360° telemetry, edits goals (comma decimal) and adds note',
        (tester) async {
      final fakeCoachRepo = _FakeCoachingRepo();
      final dossier = ClientDossier(
        organizationId: 2,
        userId: 10,
        username: 'sofia',
        displayName: 'Sofía López',
        fitnessGoal: 'HYPERTROPHY',
        experienceLevel: 'INTERMEDIATE',
        membershipStatus: 'ACTIVE',
        department: 'Diseño',
        assignedCoachUserId: 5,
        assignedCoachName: 'Coach Sara',
        targetWorkoutsPerWeek: 4,
        targetWeightKg: 64.5,
        targetCalories: 2300,
        targetProteinG: 140,
        bodyGoalSummary: 'Ganar fuerza en básicos y mejorar profundidad de sentadilla.',
        goalTargetDate: '2026-06-30',
        currentStreak: 11,
        wellnessConsentGranted: true,
        recentWellness7d: const [
          DailyWellness(
            date: '2026-12-04',
            caloriesConsumed: 2150,
            caloriesTarget: 2300,
            proteinG: 138,
            proteinTargetG: 140,
            carbsG: 230,
            carbsTargetG: 250,
            fatG: 65,
            fatTargetG: 70,
            waterMl: 2400,
            waterTargetMl: 2800,
            sleepHours: 7.8,
            energyLevel: 4,
            stressLevel: 2,
            steps: 9200,
            readinessScore: 86,
            readinessLabel: 'Óptimo',
          ),
        ],
        recovery: const Recovery(
          overall: 74,
          muscles: [
            MuscleRecovery(
              muscleGroup: 'QUADRICEPS',
              recovery: 38,
              status: 'FATIGUED',
              hoursUntilFresh: 24,
              recentSets: 14,
            ),
          ],
          biomechanics: BiomechanicsReport(
            pushSets: 12,
            pullSets: 10,
            pushPullRatio: 1.2,
            upperSets: 22,
            lowerSets: 14,
            upperLowerRatio: 1.57,
            setsLast7Days: 36,
            balanceScore: 84,
            alerts: ['Ligera sobrecarga en cuádriceps; prioriza descarga técnica.'],
            deloadRecommended: true,
          ),
        ),
        assignedRoutines: [
          AssignedRoutineAdherence(
            routine: Routine(
              id: 88,
              creatorId: 5,
              creatorUsername: 'sara',
              name: 'Hipertrofia Torso/Pierna',
              coachNote: 'Controla excéntrica en 3s',
            ),
            targetDaysPerWeek: 4,
            completedThisWeek: 3,
            completedLast30d: 14,
            weeklyAdherencePct: 75,
          ),
        ],
        notes: const [
          CoachingNote(
            id: 1,
            organizationId: 2,
            clientUserId: 10,
            clientName: 'Sofía López',
            authorUserId: 5,
            authorName: 'Coach Sara',
            category: 'TECHNIQUE',
            visibility: 'SHARED_WITH_CLIENT',
            content: 'Buena estabilidad de rodilla en sentadilla.',
            pinned: true,
          ),
        ],
        recentNudges: const [
          CoachingNudge(
            id: 1,
            organizationId: 2,
            clientUserId: 10,
            senderUserId: 5,
            senderName: 'Coach Sara',
            nudgeType: 'PRAISE',
            message: '¡Brutal semana Sofía!',
          ),
        ],
        recentWorkouts: [
          WorkoutSummary(
            id: 400,
            routineName: 'Hipertrofia Torso/Pierna',
            durationMinutes: 55,
            totalVolume: 11200,
            totalSets: 18,
            exerciseCount: 5,
          ),
        ],
        personalRecords: [
          PersonalRecord(
            exerciseId: 1,
            exerciseName: 'Sentadilla con barra',
            muscleGroup: 'QUADRICEPS',
            best1RM: 105,
            maxWeight: 90,
            maxReps: 5,
            verified: true,
            bestFormScore: 94,
          ),
        ],
      );

      await _pumpViewport(
        tester,
        const ClientDossierScreen(orgId: 2, userId: 10),
        overrides: [
          coachingRepositoryProvider.overrideWithValue(fakeCoachRepo),
          clientDossierProvider.overrideWith((ref, p) async => dossier),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: _sampleGymDashboard().organization,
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

      expect(find.text('Sofía López'), findsOneWidget);
      expect(find.text('Chat directo'), findsOneWidget);
      expect(find.text('75%'), findsWidgets);
      expect(find.text('86'), findsOneWidget);

      // Open Edit Goals sheet and test comma-decimal parsing ('63,5')
      await tester.tap(find.text('Editar objetivos'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Peso obj. (kg)'), '63,5');
      await tester.enterText(find.widgetWithText(TextField, 'Calorías (kcal)'), '2450');
      await tester.tap(find.text('Guardar y sincronizar Wellness'));
      await tester.pumpAndSettle();
      expect(fakeCoachRepo.lastWeightKg, closeTo(63.5, 0.001));
      expect(fakeCoachRepo.lastCalories, 2450);

      // Scroll to PRs and then ensure '+ Nueva nota' is visible before tapping
      await tester.ensureVisible(find.text('Sentadilla con barra'));
      await tester.pumpAndSettle();
      expect(find.text('Sentadilla con barra'), findsOneWidget);

      await tester.ensureVisible(find.text('+ Nueva nota'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ Nueva nota'));
      await tester.pumpAndSettle();

      // Verify inline validation before entering text
      await tester.ensureVisible(find.text('Guardar nota'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar nota'));
      await tester.pumpAndSettle();
      expect(find.text('Escribe una nota de al menos 2 caracteres'), findsOneWidget);

      await tester.ensureVisible(find.widgetWithText(TextField, 'Contenido de la nota'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Contenido de la nota'),
        'Subir 2.5kg en press banca el lunes.',
      );
      await tester.ensureVisible(find.text('Guardar nota'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar nota'));
      await tester.pumpAndSettle();
      expect(fakeCoachRepo.lastNoteContent, 'Subir 2.5kg en press banca el lunes.');

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });

    testWidgets('MemberPassSheet renders bright white-label pass with 220x220 QR and streak without overflow',
        (tester) async {
      final org = OrganizationSummary.fromJson({
        'id': 3,
        'name': 'Gold Power Studio',
        'slug': 'gold-power',
        'orgType': 'STUDIO',
        'inviteCode': 'STU-GOLD',
        'tagline': 'Entrenamiento 1-a-1 de precisión',
        'brandColor': '#FFC53D',
        'secondaryColor': '#22D39B',
        'myRole': 'MEMBER',
        'myMembershipStatus': 'ACTIVE',
        'myPlanName': 'Membresía Élite PT',
        'myPassToken': 'GOLD-9988',
        'myQrPayload': 'CGPASS:STU-GOLD:GOLD-9988',
      });

      await _pumpViewport(
        tester,
        Scaffold(
          body: MemberPassSheet(
            org: org,
            streakDays: 9,
            occupancyPercent: 45,
          ),
        ),
        overrides: const [],
      );

      expect(find.text('PASE DIGITAL WALLET'), findsOneWidget);
      expect(find.text('Gold Power Studio'), findsOneWidget);
      expect(find.text('GOLD-9988'), findsOneWidget);
      expect(find.text('9 días racha'), findsOneWidget);
      expect(find.text('Activo'), findsOneWidget);
      expect(find.text('Atleta'), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);

      // Ensure WCAG dark text color on bright gold brand gradient
      final titleText = tester.widget<Text>(find.text('Gold Power Studio'));
      expect(titleText.style?.color, AppTheme.background);

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });
  });

  group('6. Deep Review Fixes: Real-Time STOMP, Export Preview, Template Exercises, RBAC & Bounds', () {
    testWidgets('ReceptionKioskScreen & GymWallboardScreen handle live STOMP frames, boss defeat & malformed JSON',
        (tester) async {
      final wsHolder = _TestWsHarness();
      final dash = _sampleGymDashboard();
      final wb = WallboardData(
        organizationId: 2,
        name: 'Titan Arena',
        tagline: 'Live STOMP Test',
        brandColor: '#7C5CFF',
        secondaryColor: '#00D9FF',
        joinQrPayload: 'CGJOIN:GYM-TITAN',
        liveOccupancy: 10,
        maxCapacity: 80,
        occupancyPercent: 13,
        checkInsToday: 25,
        bossFight: const BossWallboardData(
          bossId: 44,
          name: 'Coloso de Acero',
          title: 'Jefe Semanal',
          theme: 'FIRE',
          currentHp: 12000,
          maxHp: 50000,
          hpPercent: 24.0,
          defeated: false,
          clubTotalDamage: 38000,
        ),
      );

      // 1. ReceptionKioskScreen live STOMP /topic/org/2 + malformed JSON + alreadyCheckedIn banner
      final fakeRepo = _FakeOrgRepo()
        ..nextCheckInResult = const CheckInResult(
          accessGranted: true,
          action: 'ALREADY_CHECKED_IN',
          alreadyCheckedIn: true,
          message: 'Entrada ya registrada hace unos instantes',
          memberUserId: 10,
          memberName: 'Luis Pérez',
          planName: 'Plan Ilimitado',
          membershipStatus: 'ACTIVE',
          method: 'KIOSK',
          currentOccupancy: 41,
          maxCapacity: 80,
          occupancyPercent: 51,
        );
      await _pumpViewport(
        tester,
        const ReceptionKioskScreen(orgId: 2),
        overrides: [
          webSocketServiceProvider.overrideWith((ref) => wsHolder.attach(ref)),
          organizationRepositoryProvider.overrideWithValue(fakeRepo),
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
          b2bDashboardProvider.overrideWith((ref, id) async => dash),
        ],
      );

      wsHolder.setState(WebSocketConnectionState.connected);
      wsHolder.emit(
        '/topic/org/2/staff',
        jsonEncode({
          'organizationId': 2,
          'eventType': 'CHECK_IN',
          'summary': 'Carlos fichó entrada',
          'liveOccupancy': 41,
          'occupancyPercent': 51,
        }),
      );
      // Malformed JSON frame must NOT throw
      wsHolder.emit('/topic/org/2/staff', '{bad-json');
      await tester.pump();
      expect(find.text('En vivo'), findsOneWidget);
      expect(find.text('41 / 80 personas'), findsOneWidget);
      expect(find.text('Último evento: Carlos fichó entrada'), findsOneWidget);

      // Anti-passback scan shows YA EN SALA
      await tester.enterText(find.byType(TextField).first, 'CGPASS:GYM-SOLAR:TOK10');
      await tester.tap(find.text('Registrar entrada'));
      await tester.pumpAndSettle();
      expect(find.text('YA EN SALA'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _cleanup(tester);

      // 2. GymWallboardScreen live STOMP /topic/org/2/public ONLY (never /topic/boss or /staff) + malformed JSON
      final wsHolder2 = _TestWsHarness();
      await _pumpViewport(
        tester,
        const GymWallboardScreen(orgId: 2),
        logicalSize: const Size(1280, 800),
        textScale: 1.0,
        disableAnimations: true,
        overrides: [
          webSocketServiceProvider.overrideWith((ref) => wsHolder2.attach(ref)),
          wallboardProvider.overrideWith((ref, id) async => wb),
        ],
      );
      expect(find.text('Aforo 10/80'), findsOneWidget);
      expect(find.text('24.0% HP'), findsOneWidget);

      wsHolder2.setState(WebSocketConnectionState.connected);
      wsHolder2.emit(
        '/topic/org/2/public',
        jsonEncode({
          'organizationId': 2,
          'eventType': 'CHECK_IN',
          'summary': 'Aforo actualizado',
          'liveOccupancy': 52,
          'occupancyPercent': 65,
        }),
      );
      wsHolder2.emit('/topic/org/2/public', 'not-json');
      // Cross-club /topic/boss events MUST be ignored on Wallboard (security channel split)
      wsHolder2.emit(
        '/topic/boss',
        jsonEncode({
          'id': 99,
          'bossId': 44,
          'bossName': 'Coloso de Acero',
          'bossCurrentHp': 0,
          'bossMaxHp': 50000,
          'bossDefeated': true,
          'justDefeated': true,
          'userId': 1,
          'username': 'ana',
          'displayName': 'Ana Ruiz',
          'damage': 12000,
          'critical': true,
          'headline': '¡Victoria épica del club!',
        }),
      );
      await tester.pump();

      expect(find.text('EN VIVO'), findsOneWidget);
      expect(find.text('Aforo 52/80'), findsOneWidget);
      expect(find.text('65%'), findsOneWidget);
      expect(find.text('¡Victoria épica del club!'), findsNothing);
      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });

    testWidgets('Export preview on mobile/web (savedPath: null) opens cleanly without deactivated context crash',
        (tester) async {
      final fakeRepo = _FakeOrgRepo();
      final dash = _sampleGymDashboard(myRole: 'OWNER');

      await _pumpViewport(
        tester,
        B2bDashboardScreen(
          orgId: 2,
          exportRunner: ({required filename, required content, required openInBrowser}) async =>
              const ExportSaveResult(savedPath: null, copiedToClipboard: true),
        ),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          organizationRepositoryProvider.overrideWithValue(fakeRepo),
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

      await tester.tap(find.byTooltip('Exportar informe ejecutivo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('KPIs y Roster (CSV)'));
      await tester.pumpAndSettle();

      // Preview dialog appears cleanly AFTER bottom sheet closed (zero deactivated-context exception!)
      expect(find.text('Vista previa CSV · Solar Fitness Club'), findsOneWidget);
      expect(find.textContaining('mrr,8450'), findsOneWidget);
      await tester.tap(find.text('Copiar todo'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });

    testWidgets('CreateTemplateSheet validates & submits non-empty catalog exercises matching backend RoutineCreateRequest',
        (tester) async {
      final fakeCoachRepo = _FakeCoachingRepo();
      final dash = _sampleGymDashboard(myRole: 'OWNER');
      final catalog = [
        Exercise(id: 101, name: 'Sentadilla con barra', muscleGroup: 'QUADRICEPS', category: 'STRENGTH', isDefault: true),
        Exercise(id: 102, name: 'Press de banca', muscleGroup: 'CHEST', category: 'STRENGTH', isDefault: true),
        Exercise(id: 103, name: 'Ejercicio Privado Custom', muscleGroup: 'BACK', category: 'STRENGTH', isDefault: false),
      ];

      await _pumpViewport(
        tester,
        const B2bDashboardScreen(orgId: 2),
        logicalSize: const Size(1280, 800),
        textScale: 1.0,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          coachingRepositoryProvider.overrideWithValue(fakeCoachRepo),
          allExercisesProvider.overrideWith((ref) async => catalog),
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
          coachingAnalyticsProvider.overrideWith(
            (ref, id) async => const CoachingAnalytics(
              organizationId: 2,
              coachedMemberCount: 1,
              uncoachedMemberCount: 1,
              coachedRetentionPct: 100,
              uncoachedRetentionPct: 50,
              retentionLiftPct: 50,
              coachedAvgWorkouts30d: 10,
              uncoachedAvgWorkouts30d: 4,
            ),
          ),
          coachingTemplatesProvider.overrideWith((ref, id) async => const []),
          coachingRosterProvider.overrideWith(
            (ref, p) async => const CoachingRoster(organizationId: 2, coaches: [], clients: []),
          ),
        ],
      );

      await tester.tap(find.text('Coaching CRM'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ Nueva plantilla'));
      await tester.pumpAndSettle();

      // Custom non-default exercise must be filtered out (backend catalogOnly=true)
      expect(find.text('Sentadilla con barra'), findsOneWidget);
      expect(find.text('Ejercicio Privado Custom'), findsNothing);

      // Submit without selecting any exercise -> inline validation error!
      await tester.enterText(find.widgetWithText(TextField, 'Nombre de la plantilla'), 'Fuerza Club 4D');
      await tester.ensureVisible(find.text('Crear plantilla del club'));
      await tester.tap(find.text('Crear plantilla del club'));
      await tester.pumpAndSettle();
      expect(find.text('Selecciona al menos 1 ejercicio del catálogo'), findsOneWidget);
      expect(fakeCoachRepo.lastCreatedTemplate, isNull);

      // Select catalog exercises & submit -> valid payload with exercises list!
      await tester.tap(find.text('Sentadilla con barra'));
      await tester.tap(find.text('Press de banca'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Crear plantilla del club'));
      await tester.tap(find.text('Crear plantilla del club'));
      await tester.pumpAndSettle();

      expect(fakeCoachRepo.lastCreatedTemplate, isNotNull);
      final submittedExercises = fakeCoachRepo.lastCreatedTemplate!['exercises'] as List;
      expect(submittedExercises.length, 2);
      expect((submittedExercises.first as Map)['exerciseId'], 101);
      expect((submittedExercises.first as Map)['targetSets'], 3);
      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });

    testWidgets('COACH role fires ZERO admin-only providers, hides SaaS plan prices & admin exports; STARTER sees upgrade gate',
        (tester) async {
      var quotesCalls = 0;
      var analyticsCalls = 0;
      var hrCalls = 0;
      final coachDash = _sampleGymDashboard(myRole: 'COACH');

      await _pumpViewport(
        tester,
        const B2bDashboardScreen(orgId: 2),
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
          orgQuotesProvider.overrideWith((ref, id) async {
            quotesCalls++;
            return const [];
          }),
          coachingAnalyticsProvider.overrideWith((ref, id) async {
            analyticsCalls++;
            return const CoachingAnalytics(
              organizationId: 2,
              coachedMemberCount: 0,
              uncoachedMemberCount: 0,
              coachedRetentionPct: 0,
              uncoachedRetentionPct: 0,
              retentionLiftPct: 0,
              coachedAvgWorkouts30d: 0,
              uncoachedAvgWorkouts30d: 0,
            );
          }),
          hrDashboardProvider.overrideWith((ref, id) async {
            hrCalls++;
            return HrDashboard.fromJson({'organizationId': id});
          }),
          coachingTemplatesProvider.overrideWith((ref, id) async => const []),
          coachingRosterProvider.overrideWith(
            (ref, p) async => const CoachingRoster(
              organizationId: 2,
              coaches: [
                CoachSummary(
                  userId: 5,
                  username: 'sara',
                  displayName: 'Coach Sara',
                  role: 'COACH',
                  specialty: 'Hipertrofia',
                  capacity: 20,
                  assignedClients: 8,
                  utilizationPct: 40,
                ),
              ],
              clients: [],
            ),
          ),
        ],
      );

      // Export sheet for COACH hides CSV/HTML admin-only exports, keeps text summary
      await tester.tap(find.byTooltip('Exportar informe ejecutivo'));
      await tester.pumpAndSettle();
      expect(find.text('KPIs y Roster (CSV)'), findsNothing);
      expect(find.text('Copiar resumen ejecutivo (Texto)'), findsOneWidget);
      await tester.tap(find.text('Copiar resumen ejecutivo (Texto)'));
      await tester.pumpAndSettle();

      // Licencia SaaS hides plan pricing & never calls orgQuotesProvider
      await tester.ensureVisible(find.text('Licencia SaaS'));
      await tester.tap(find.text('Licencia SaaS'));
      await tester.pumpAndSettle();
      expect(find.text('Cambiar o ampliar licencia'), findsNothing);
      expect(quotesCalls, 0);

      // Coaching CRM shows COACH's own utilization card without calling admin-only coachingAnalyticsProvider
      await tester.ensureVisible(find.text('Coaching CRM'));
      await tester.tap(find.text('Coaching CRM'));
      await tester.pumpAndSettle();
      expect(find.text('MI CARGA DE ENTRENADOR'), findsOneWidget);
      expect(find.text('Coach Sara'), findsOneWidget);
      expect(analyticsCalls, 0);
      expect(hrCalls, 0);

      expect(tester.takeException(), isNull);
      await _cleanup(tester);

      // STARTER org hitting 403 PLAN_UPGRADE_REQUIRED in Coaching CRM renders PlanUpgradeGateCard
      await _pumpViewport(
        tester,
        const B2bDashboardScreen(orgId: 2),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          b2bDashboardProvider.overrideWith((ref, id) async => _sampleGymDashboard(myRole: 'OWNER')),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: _sampleGymDashboard(myRole: 'OWNER').organization,
              occupancyPercent: 35,
              checkInsToday: 52,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
          coachingAnalyticsProvider.overrideWith((ref, id) async => throw _planUpgrade403('COACHING_CRM', 'PRO')),
          coachingTemplatesProvider.overrideWith((ref, id) async => const []),
          coachingRosterProvider.overrideWith((ref, p) async => throw _planUpgrade403('COACHING_CRM', 'PRO')),
        ],
      );
      await tester.ensureVisible(find.text('Coaching CRM'));
      await tester.tap(find.text('Coaching CRM'));
      await tester.pumpAndSettle();
      expect(find.text('CRM 360° de Entrenadores'), findsOneWidget);
      expect(find.text('Ver Plan Pro'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _cleanup(tester);

      // Corporate COACH opens Bienestar RRHH tab -> ZERO calls to admin-only hrDashboardProvider!
      var corpHrCalls = 0;
      final corpCoachDash = B2bDashboard.fromJson({
        'organization': {
          'id': 9,
          'name': 'Iberia Tech Wellness',
          'slug': 'iberia-tech',
          'orgType': 'CORPORATE',
          'inviteCode': 'CORP-IB',
          'myRole': 'COACH',
        },
        'totalMembers': 40,
        'activeMembers': 35,
        'trialMembers': 0,
        'expiredMembers': 5,
        'estimatedMrrEur': 0.0,
        'mrrAtRiskEur': 0.0,
        'saasPlanMonthlyEur': 0.0,
        'liveOccupancy': 8,
        'occupancyPercent': 10,
        'checkInsToday': 12,
        'checkInsLast7Days': 80,
        'retentionRatePct': 88.0,
        'activeParticipationPct': 75.0,
        'atRiskCount': 0,
        'members': [],
        'atRiskMembers': [],
        'recentCheckIns': [],
        'departments': [
          {
            'department': 'Ingeniería',
            'members': 20,
            'activeMembers': 16,
            'totalWorkouts30d': 88,
            'participationPct': 80.0,
          },
        ],
        'peakHours': [],
      });
      await _pumpViewport(
        tester,
        const B2bDashboardScreen(orgId: 9),
        overrides: [
          currentUserIdProvider.overrideWithValue(5),
          b2bDashboardProvider.overrideWith((ref, id) async => corpCoachDash),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: corpCoachDash.organization,
              occupancyPercent: 10,
              checkInsToday: 12,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
          hrDashboardProvider.overrideWith((ref, id) async {
            corpHrCalls++;
            return HrDashboard.fromJson({'organizationId': id});
          }),
          orgChallengesProvider.overrideWith((ref, id) async => const []),
        ],
      );
      await tester.tap(find.text('Bienestar RRHH'));
      await tester.pumpAndSettle();
      expect(corpHrCalls, 0);
      expect(find.textContaining('RGPD RRHH'), findsOneWidget);
      expect(find.text('Ingeniería'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });

    testWidgets('ClientDossierScreen uses latest (.last) readiness, enforces backend goal bounds & note RBAC',
        (tester) async {
      final fakeCoachRepo = _FakeCoachingRepo();
      final dossier = ClientDossier(
        organizationId: 2,
        userId: 10,
        username: 'sofia',
        displayName: 'Sofía López',
        membershipStatus: 'ACTIVE',
        wellnessConsentGranted: true,
        // Ascending by logDate (as backend OrderByLogDateAsc returns): 52 is 4 days ago, 89 is TODAY!
        recentWellness7d: const [
          DailyWellness(
            date: '2026-12-01',
            caloriesConsumed: 1800,
            caloriesTarget: 2200,
            proteinG: 100,
            proteinTargetG: 140,
            carbsG: 180,
            carbsTargetG: 220,
            fatG: 60,
            fatTargetG: 70,
            waterMl: 1500,
            waterTargetMl: 2500,
            sleepHours: 5.5,
            energyLevel: 2,
            stressLevel: 4,
            steps: 4500,
            readinessScore: 52,
            readinessLabel: 'Fatiga',
          ),
          DailyWellness(
            date: '2026-12-04',
            caloriesConsumed: 2150,
            caloriesTarget: 2200,
            proteinG: 138,
            proteinTargetG: 140,
            carbsG: 210,
            carbsTargetG: 220,
            fatG: 64,
            fatTargetG: 70,
            waterMl: 2500,
            waterTargetMl: 2500,
            sleepHours: 8.1,
            energyLevel: 5,
            stressLevel: 1,
            steps: 10200,
            readinessScore: 89,
            readinessLabel: 'Óptimo',
          ),
        ],
        notes: const [
          CoachingNote(
            id: 1,
            organizationId: 2,
            clientUserId: 10,
            clientName: 'Sofía López',
            authorUserId: 5, // Written by Coach Sara
            authorName: 'Coach Sara',
            category: 'INJURY', // Long Spanish label: 'Lesión / Molestia'
            visibility: 'STAFF_ONLY',
            content: 'Molestia leve en hombro derecho; evitar press tras nuca.',
            pinned: true,
          ),
        ],
      );

      // Logged in as Coach B (userId 77, role COACH) -> cannot edit/delete Coach Sara's note!
      await _pumpViewport(
        tester,
        const ClientDossierScreen(orgId: 2, userId: 10),
        overrides: [
          currentUserIdProvider.overrideWithValue(77),
          coachingRepositoryProvider.overrideWithValue(fakeCoachRepo),
          clientDossierProvider.overrideWith((ref, p) async => dossier),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: _sampleGymDashboard(myRole: 'COACH').organization,
              occupancyPercent: 35,
              checkInsToday: 52,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
        ],
      );

      // Must show TODAY's readiness (89), NOT oldest day's (52)!
      expect(find.text('89'), findsOneWidget);
      expect(find.text('52'), findsNothing);

      // Scroll to notes -> non-author COACH sees note but ZERO edit/delete/pin buttons
      await tester.ensureVisible(find.text('Lesión / Molestia'));
      await tester.pumpAndSettle();
      expect(find.text('Lesión / Molestia'), findsOneWidget);
      expect(find.byTooltip('Editar nota'), findsNothing);
      expect(find.byTooltip('Eliminar nota'), findsNothing);

      // Open Edit Goals sheet and verify exact backend UpdateClientGoalsRequest bounds
      await tester.ensureVisible(find.text('Editar objetivos'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Editar objetivos'));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'Días/semana'), '8');
      await tester.enterText(find.widgetWithText(TextField, 'Peso obj. (kg)'), '30');
      await tester.enterText(find.widgetWithText(TextField, 'Calorías (kcal)'), '900');
      await tester.enterText(find.widgetWithText(TextField, 'Proteína (g)'), '35');
      await tester.ensureVisible(find.text('Guardar y sincronizar Wellness'));
      await tester.tap(find.text('Guardar y sincronizar Wellness'));
      await tester.pumpAndSettle();

      expect(find.text('Entre 1 y 7 días'), findsOneWidget);
      expect(find.text('Entre 35 y 250 kg'), findsOneWidget);
      expect(find.text('Entre 1000 y 8000'), findsOneWidget);
      expect(find.text('Entre 40 y 400 g'), findsOneWidget);
      expect(fakeCoachRepo.lastCalories, isNull);

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });

    testWidgets('ClubHubScreen renders MyCoachingPlan nudges, Dept Challenge Standings, live MemberPassSheet streak & CreateOrg bounds',
        (tester) async {
      final fakeRepo = _FakeOrgRepo();
      final corpOrg = OrganizationSummary.fromJson({
        'id': 7,
        'name': 'NovaTech Corp',
        'slug': 'novatech',
        'orgType': 'CORPORATE',
        'inviteCode': 'CORP-7',
        'brandColor': '#22D39B',
        'secondaryColor': '#00D9FF',
        'myRole': 'MEMBER',
        'myMembershipStatus': 'ACTIVE',
        'myPassToken': 'TOK-77',
        'myQrPayload': 'CGPASS:CORP-7:TOK-77',
      });
      final detail = OrganizationDetail(
        organization: corpOrg,
        occupancyPercent: 20,
        checkInsToday: 15,
        upcomingClasses: const [],
        announcements: const [],
        leaderboard: const [],
        myCoachingPlan: const MyCoachingPlan(
          organizationId: 7,
          recentNudges: [
            CoachingNudge(
              id: 1,
              organizationId: 7,
              clientUserId: 1,
              senderUserId: 3,
              senderName: 'Coach Elena',
              nudgeType: 'PRAISE',
              message: '¡Excelente racha esta semana!',
            ),
          ],
        ),
      );

      await _pumpViewport(
        tester,
        const ClubHubScreen(),
        logicalSize: const Size(1280, 800),
        textScale: 1.0,
        overrides: [
          organizationRepositoryProvider.overrideWithValue(fakeRepo),
          streakProvider.overrideWith(
            (ref) async => Streak(currentStreak: 12, longestStreak: 20, multiplier: 1.2),
          ),
          myOrganizationsProvider.overrideWith((ref) async => [corpOrg]),
          organizationDetailProvider.overrideWith((ref, id) async => detail),
          departmentLeaderboardProvider.overrideWith((ref, id) async => const []),
          orgChallengesProvider.overrideWith(
            (ref, id) async => [
              Challenge(
                id: 5,
                title: 'Reto Pasos Primavera',
                description: 'Equipos por departamento',
                type: 'MONTHLY',
                scope: 'ORG',
                teamMode: 'DEPARTMENT',
                participantCount: 30,
                rewardXp: 250,
              ),
            ],
          ),
        ],
      );

      // 1. Nudge-only MyCoachingPlan renders cleanly
      expect(find.text('MENSAJES DE TU ENTRENADOR'), findsOneWidget);
      expect(find.text('¡Excelente racha esta semana!'), findsOneWidget);

      // 2. Opening MemberPassSheet lazily reads live streakProvider ('12 días racha')
      await tester.tap(find.byIcon(Icons.open_in_full_rounded));
      await tester.pumpAndSettle();
      expect(find.text('12 días racha'), findsOneWidget);
      await tester.tap(find.byTooltip('Cerrar pase'));
      await tester.pumpAndSettle();

      // 3. Department Challenge Standings sheet opens and shows ranked departments
      await tester.drag(find.byType(ListView).first, const Offset(0, -350));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Ranking deptos'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ranking deptos'));
      await tester.pumpAndSettle();
      expect(find.text('Clasificación por departamentos'), findsOneWidget);
      expect(find.text('Ingeniería'), findsOneWidget);
      expect(find.text('Producto'), findsOneWidget);
      Navigator.of(tester.element(find.text('Clasificación por departamentos'))).pop();
      await tester.pumpAndSettle();

      // 4. CreateOrganizationSheet validates maxCapacity <= 2000 & comma decimals ('59,90')
      await tester.drag(find.byType(ListView).first, const Offset(0, 350));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Nuevo Club / Empresa'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nuevo Club / Empresa'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Nombre del centro'), 'Iron Studio');
      await tester.enterText(find.widgetWithText(TextField, 'Cuota €/mes'), '59,90');
      await tester.enterText(find.widgetWithText(TextField, 'Aforo máximo simultáneo'), '3000');
      await tester.ensureVisible(find.text('Crear y activar ahora'));
      await tester.tap(find.text('Crear y activar ahora'));
      await tester.pumpAndSettle();
      expect(find.text('Aforo entre 5 y 2000'), findsOneWidget);
      expect(fakeRepo.createOrgCalls, 0);

      await tester.enterText(find.widgetWithText(TextField, 'Aforo máximo simultáneo'), '150');
      await tester.ensureVisible(find.text('Crear y activar ahora'));
      await tester.tap(find.text('Crear y activar ahora'));
      await tester.pumpAndSettle();
      expect(fakeRepo.createOrgCalls, 1);
      expect(fakeRepo.lastCreatedOrgFee, closeTo(59.90, 0.001));

      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });

    testWidgets('CreateClassSheet & MemberManageSheet enforce validation bounds, ADMIN role cap, remove & transferOwnership',
        (tester) async {
      final fakeRepo = _FakeOrgRepo();
      final ownerDash = _sampleGymDashboard(myRole: 'OWNER');

      await _pumpViewport(
        tester,
        const B2bDashboardScreen(orgId: 2),
        logicalSize: const Size(1280, 800),
        textScale: 1.0,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          organizationRepositoryProvider.overrideWithValue(fakeRepo),
          b2bDashboardProvider.overrideWith((ref, id) async => ownerDash),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: ownerDash.organization,
              occupancyPercent: 35,
              checkInsToday: 52,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
        ],
      );

      // 1. CreateClassSheet validates durationMinutes <= 180
      await tester.tap(find.text('QR & Clases'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Programar clase'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Título'), 'Fuerza Pro');
      await tester.enterText(find.widgetWithText(TextField, 'Duración (min)'), '220');
      await tester.ensureVisible(find.text('Publicar clase'));
      await tester.tap(find.text('Publicar clase'));
      await tester.pumpAndSettle();
      expect(find.text('Entre 15 y 180 min'), findsOneWidget);
      expect(fakeRepo.createClassCalls, 0);

      await tester.enterText(find.widgetWithText(TextField, 'Duración (min)'), '60');
      await tester.ensureVisible(find.text('Publicar clase'));
      await tester.tap(find.text('Publicar clase'));
      await tester.pumpAndSettle();
      expect(fakeRepo.createClassCalls, 1);
      expect(fakeRepo.lastClassDuration, 60);

      // 2. MemberManageSheet as OWNER shows Administrador & Transferir propiedad and calls transferOwnership
      await tester.tap(find.text('Retención IA'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cuota / Rol').first);
      await tester.pumpAndSettle();
      expect(find.text('Administrador'), findsOneWidget);
      expect(find.text('Transferir propiedad'), findsOneWidget);
      await tester.tap(find.text('Transferir propiedad'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('obsidian_confirm_dialog_card')),
          matching: find.text('Transferir propiedad'),
        ),
      );
      await tester.pumpAndSettle();
      expect(fakeRepo.transferOwnershipCalls, 1);

      // 3. Remove member confirmation calls removeMember
      await tester.tap(find.text('Cuota / Rol').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dar de baja'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('obsidian_confirm_dialog_card')),
          matching: find.text('Dar de baja'),
        ),
      );
      await tester.pumpAndSettle();
      expect(fakeRepo.removeMemberCalls, 1);

      expect(tester.takeException(), isNull);
      await _cleanup(tester);

      // 4. MemberManageSheet as ADMIN hides Administrador role & Transferir propiedad
      await _pumpViewport(
        tester,
        const B2bDashboardScreen(orgId: 2),
        logicalSize: const Size(1280, 800),
        textScale: 1.0,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          organizationRepositoryProvider.overrideWithValue(fakeRepo),
          b2bDashboardProvider.overrideWith((ref, id) async => _sampleGymDashboard(myRole: 'ADMIN')),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: _sampleGymDashboard(myRole: 'ADMIN').organization,
              occupancyPercent: 35,
              checkInsToday: 52,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
        ],
      );
      await tester.tap(find.text('Retención IA'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cuota / Rol').first);
      await tester.pumpAndSettle();
      expect(find.text('Administrador'), findsNothing);
      expect(find.text('Transferir propiedad'), findsNothing);
      expect(tester.takeException(), isNull);
      await _cleanup(tester);
    });
  });
}

DioException _planUpgrade403(String feature, String requiredTier) => DioException(
      requestOptions: RequestOptions(path: '/test'),
      type: DioExceptionType.badResponse,
      response: Response(
        requestOptions: RequestOptions(path: '/test'),
        statusCode: 403,
        data: {
          'code': 'PLAN_UPGRADE_REQUIRED',
          'error': 'Esta función requiere Plan $requiredTier.',
          'feature': feature,
          'requiredTier': requiredTier,
        },
      ),
    );

class _TestWsHarness {
  _FakeWebSocketService? _service;

  WebSocketService attach(Ref ref) {
    _service = _FakeWebSocketService(ref);
    ref.onDispose(_service!.dispose);
    return _service!;
  }

  void setState(WebSocketConnectionState next) => _service?.pushState(next);
  void emit(String destination, String body) => _service?.emitFrame(destination, body);
}

class _FakeWebSocketService extends WebSocketService {
  final Map<String, List<TopicMessageCallback>> _callbacks = {};
  final StreamController<WebSocketConnectionState> _fakeState =
      StreamController<WebSocketConnectionState>.broadcast();
  final StreamController<void> _fakeReconnect = StreamController<void>.broadcast();
  WebSocketConnectionState _current = WebSocketConnectionState.disconnected;

  _FakeWebSocketService(super.ref) : super(isTestEnv: true);

  @override
  WebSocketConnectionState get state => _current;

  @override
  Stream<WebSocketConnectionState> get stateStream => _fakeState.stream;

  @override
  Stream<void> get onReconnect => _fakeReconnect.stream;

  @override
  VoidCallback subscribe(
    String destination,
    TopicMessageCallback callback, {
    Map<String, String>? headers,
  }) {
    _callbacks.putIfAbsent(destination, () => []).add(callback);
    return () => _callbacks[destination]?.remove(callback);
  }

  void pushState(WebSocketConnectionState next) {
    _current = next;
    if (!_fakeState.isClosed) _fakeState.add(next);
  }

  void emitFrame(String destination, String body) {
    final list = _callbacks[destination];
    if (list == null) return;
    final frame = StompFrame(command: 'MESSAGE', headers: const {}, body: body);
    for (final cb in List<TopicMessageCallback>.from(list)) {
      cb(frame);
    }
  }

  @override
  void dispose() {
    _callbacks.clear();
    if (!_fakeState.isClosed) _fakeState.close();
    if (!_fakeReconnect.isClosed) _fakeReconnect.close();
    super.dispose();
  }
}
