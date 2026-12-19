import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';
import 'package:carvigym/app.dart';
import 'package:carvigym/config/router.dart';
import 'package:carvigym/config/spanish_labels.dart';
import 'package:carvigym/config/theme.dart';
import 'package:carvigym/models/auth.dart';
import 'package:carvigym/models/boss.dart';
import 'package:carvigym/models/chat.dart';
import 'package:carvigym/models/coach.dart';
import 'package:carvigym/models/coaching.dart';
import 'package:carvigym/models/exercise.dart';
import 'package:carvigym/models/gamification.dart';
import 'package:carvigym/models/organization.dart';
import 'package:carvigym/models/progress.dart';
import 'package:carvigym/models/ranking.dart';
import 'package:carvigym/models/recovery.dart';
import 'package:carvigym/models/routine.dart';
import 'package:carvigym/models/social.dart';
import 'package:carvigym/models/stats.dart';
import 'package:carvigym/models/user.dart';
import 'package:carvigym/models/wellness.dart';
import 'package:carvigym/models/workout.dart';
import 'package:carvigym/models/workout_set.dart';
import 'package:carvigym/models/wrapped.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/providers/boss_provider.dart';
import 'package:carvigym/providers/chat_provider.dart';
import 'package:carvigym/providers/coach_provider.dart';
import 'package:carvigym/providers/coaching_provider.dart';
import 'package:carvigym/providers/exercise_provider.dart';
import 'package:carvigym/providers/friends_provider.dart';
import 'package:carvigym/providers/gamification_provider.dart';
import 'package:carvigym/providers/organization_provider.dart';
import 'package:carvigym/providers/ranking_provider.dart';
import 'package:carvigym/providers/routine_provider.dart';
import 'package:carvigym/providers/social_provider.dart';
import 'package:carvigym/providers/stats_provider.dart';
import 'package:carvigym/providers/wellness_provider.dart';
import 'package:carvigym/providers/workout_provider.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/auth_repository.dart';
import 'package:carvigym/repositories/coach_repository.dart';
import 'package:carvigym/repositories/coaching_repository.dart';
import 'package:carvigym/repositories/organization_repository.dart';
import 'package:carvigym/repositories/wellness_repository.dart';
import 'package:carvigym/repositories/workout_repository.dart';
import 'package:carvigym/screens/club/client_dossier_screen.dart';
import 'package:carvigym/screens/club/club_hub_screen.dart';
import 'package:carvigym/screens/club/gym_wallboard_screen.dart';
import 'package:carvigym/screens/club/reception_kiosk_screen.dart';
import 'package:carvigym/screens/home/home_screen.dart';
import 'package:carvigym/screens/social/compare_screen.dart';
import 'package:carvigym/widgets/progress_widgets.dart';
import 'package:carvigym/widgets/ui/aurora_background.dart';
import 'package:carvigym/widgets/ui/ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

class _RecordingAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  final ResponseBody Function(RequestOptions options) responder;
  _RecordingAdapter(this.responder);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return responder(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

ResponseBody _plain(String body, [int status = 200]) => ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: ['text/plain; charset=utf-8'],
      },
    );

class _CountingCoachRepo extends CoachRepository {
  int getMessagesCalls = 0;
  int getConversationsCalls = 0;
  bool failDelete = false;

  _CountingCoachRepo() : super(Dio());

  @override
  Future<List<CoachMessage>> getMessages({int? conversationId}) async {
    getMessagesCalls++;
    return const [];
  }

  @override
  Future<List<CoachConversation>> getConversations() async {
    getConversationsCalls++;
    return const [];
  }

  @override
  Future<void> deleteConversation(int id) async {
    if (failDelete) {
      throw DioException(
        requestOptions: RequestOptions(path: '/coach/conversations/$id'),
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: RequestOptions(path: '/coach/conversations/$id'),
          statusCode: 403,
          data: {'error': 'No tienes permiso para borrar esta conversación'},
        ),
      );
    }
  }
}

void main() {
  group('1. BrandTheme WCAG contrast & AppTheme.buildDarkTheme', () {
    test('parseHexColor handles valid, prefix-less, 8-digit, null and malformed values', () {
      expect(parseHexColor('#FF8A00'), const Color(0xFFFF8A00));
      expect(parseHexColor('22d39b'), const Color(0xFF22D39B));
      expect(parseHexColor(' #807C5CFF '), const Color(0x807C5CFF));
      expect(parseHexColor(null), AppTheme.primary);
      expect(parseHexColor(''), AppTheme.primary);
      expect(parseHexColor('#ZZZZZZ', fallback: AppTheme.accent), AppTheme.accent);
      expect(parseHexColor('#123', fallback: AppTheme.hot), AppTheme.hot);
    });

    test('bright brand colors select dark foreground with >= 4.4:1 contrast across stops', () {
      const brightPalette = [
        Color(0xFFFF8A00),
        Color(0xFF22D39B),
        Color(0xFF00D9FF),
        Color(0xFFFFC53D),
        Color(0xFFFFFFFF),
        Color(0xFFFACC15),
      ];
      for (final color in brightPalette) {
        final brand = BrandTheme.fromColors(
          primary: color,
          secondary: const Color(0xFF00D9FF),
          isWhiteLabeled: true,
          clubName: 'Bright Club',
        );
        expect(brand.onPrimary, AppTheme.background, reason: 'bright $color needs dark text');
        expect(contrastRatio(brand.onPrimary, brand.primary), greaterThanOrEqualTo(4.4));
        for (final stop in brand.brandGradient.colors) {
          expect(
            contrastRatio(brand.onBrandGradient, stop),
            greaterThanOrEqualTo(4.4),
            reason: 'gradient stop $stop for primary $color failed contrast',
          );
        }
      }
    });

    test('dark brand colors lift lightness for >= 3.2:1 on AppTheme.card while capping L <= 0.78', () {
      const darkPalette = [
        Color(0xFF1A0B2E),
        Color(0xFF0D1B2A),
        Color(0xFF000080),
        Color(0xFF000000),
        Color(0xFF3B1E9C),
      ];
      for (final raw in darkPalette) {
        final brand = BrandTheme.fromColors(
          primary: raw,
          secondary: const Color(0xFF1E3A8A),
          isWhiteLabeled: true,
          clubName: 'Dark Club',
        );
        expect(
          contrastRatio(brand.primary, AppTheme.card),
          greaterThanOrEqualTo(3.2),
          reason: 'dark color $raw must be lifted for dark-surface legibility',
        );
        expect(HSLColor.fromColor(brand.primary).lightness, lessThanOrEqualTo(0.781));
        expect(contrastRatio(brand.onPrimary, brand.primary), greaterThanOrEqualTo(4.4));
      }
    });

    test('extreme mixed primary/secondary pairs maintain >= 4.4:1 across all stops and midpoints', () {
      const pairs = [
        (Color(0xFF1E3A8A), Color(0xFFFFC53D)),
        (Color(0xFFFF4444), Color(0xFF0033CC)),
        (Color(0xFF22D39B), Color(0xFF2D1065)),
      ];
      for (final (p, s) in pairs) {
        final brand = BrandTheme.fromColors(
          primary: p,
          secondary: s,
          isWhiteLabeled: true,
          clubName: 'Mixed Club',
        );
        final stops = brand.brandGradient.colors;
        for (var i = 0; i < stops.length; i++) {
          expect(contrastRatio(brand.onBrandGradient, stops[i]), greaterThanOrEqualTo(4.4));
          if (i + 1 < stops.length) {
            final mid = Color.lerp(stops[i], stops[i + 1], 0.5)!;
            expect(contrastRatio(brand.onBrandGradient, mid), greaterThanOrEqualTo(4.4));
          }
        }
      }
    });

    test('buildDarkTheme wires BrandTheme extension, chips, buttons, sliders and scroll behavior', () {
      final brand = BrandTheme.fromColors(
        primary: const Color(0xFFFFC53D),
        secondary: const Color(0xFF22D39B),
        isWhiteLabeled: true,
        clubName: 'Gold Gym',
        clubTagline: 'Fuerza Elite',
        orgId: 42,
      );
      final theme = AppTheme.buildDarkTheme(brand: brand);
      expect(theme.extension<BrandTheme>()?.clubName, 'Gold Gym');
      expect(theme.colorScheme.primary, brand.primary);
      expect(theme.colorScheme.onPrimary, AppTheme.background);
      expect(theme.chipTheme.secondaryLabelStyle?.color, AppTheme.background);
      expect(theme.tabBarTheme.indicatorColor, brand.primary);
      expect(theme.sliderTheme.activeTrackColor, brand.primary);
      expect(theme.navigationRailTheme.selectedIconTheme?.color, brand.primary);

      final lerped = BrandTheme.defaultBrand.lerp(brand, 0.5);
      expect(lerped.clubName, 'Gold Gym');

      const scroll = AppScrollBehavior();
      expect(
        scroll.dragDevices,
        containsAll([PointerDeviceKind.mouse, PointerDeviceKind.trackpad, PointerDeviceKind.touch]),
      );
    });
  });

  group('2. SpanishLabels complete enum coverage', () {
    test('maps every backend enum cleanly to Spanish without leaking raw English values', () {
      for (final s in ['ACTIVE', 'TRIAL', 'PENDING', 'PAUSED', 'EXPIRED', 'LEFT']) {
        final label = SpanishLabels.membershipStatusLabel(s);
        expect(label, isNot(equals(s)));
        expect(label, isNotEmpty);
        expect(SpanishLabels.membershipStatusColor(s), isA<Color>());
      }
      for (final r in ['OWNER', 'ADMIN', 'COACH', 'MEMBER']) {
        expect(SpanishLabels.roleLabel(r), isNot(equals(r)));
        expect(SpanishLabels.roleColor(r), isA<Color>());
      }
      expect(SpanishLabels.roleLabel('MEMBER', orgType: 'CORPORATE'), 'Empleado');
      expect(SpanishLabels.roleLabel('MEMBER', orgType: 'STUDIO'), 'Atleta');

      for (final t in ['GYM', 'CORPORATE', 'STUDIO', 'CHAIN']) {
        expect(SpanishLabels.orgTypeLabel(t), isNot(equals(t)));
        expect(SpanishLabels.orgTypeColor(t), isA<Color>());
        expect(SpanishLabels.orgTypeIcon(t), isA<IconData>());
      }
      for (final c in ['LOW', 'MEDIUM', 'HIGH', 'CRITICAL']) {
        expect(SpanishLabels.churnRiskLabel(c), isNot(equals(c)));
        expect(SpanishLabels.churnRiskColor(c), isA<Color>());
      }
      for (final cat in ['STRENGTH', 'HIIT', 'YOGA', 'PILATES', 'SPINNING', 'BOXING', 'MOBILITY']) {
        expect(SpanishLabels.classCategoryLabel(cat), isNotEmpty);
      }
      for (final m in ['QR', 'MANUAL', 'KIOSK', 'NFC', 'STAFF']) {
        expect(SpanishLabels.checkInMethodLabel(m), isNotEmpty);
      }
      for (final tier in ['STARTER', 'PRO', 'ENTERPRISE']) {
        expect(SpanishLabels.subscriptionTierLabel(tier), isNot(equals(tier)));
      }
      // Graceful fallback for null/unknown
      expect(SpanishLabels.membershipStatusLabel(null), 'Sin estado');
      expect(SpanishLabels.churnRiskLabel('UNKNOWN'), 'Sin datos');
    });
  });

  group('3. Hardened Models & New DTOs fromJson parsing', () {
    test('parses complete OrganizationSummary, Detail, CheckIn, Member, Wallboard, HR, Plan & Quote', () {
      final org = OrganizationSummary.fromJson({
        'id': 7,
        'name': 'Titan Corp Wellness',
        'slug': 'titan-corp',
        'orgType': 'CORPORATE',
        'inviteCode': 'CORP-TITAN',
        'tagline': 'Salud para tu equipo',
        'logoUrl': '/uploads/logos/7.png',
        'brandColor': '#00B4D8',
        'secondaryColor': '#22D39B',
        'subscriptionTier': 'STARTER',
        'effectiveSubscriptionTier': 'ENTERPRISE',
        'billingCycle': 'ANNUAL',
        'trialTier': 'ENTERPRISE',
        'trialEndsAt': DateTime.now().add(const Duration(days: 10)).toIso8601String(),
        'isDemo': true,
        'parentOrganizationId': 2,
        'siteLabel': 'Sede Norte',
        'requireJoinApproval': true,
        'maxMembers': 5000,
        'maxStaffSeats': 100,
        'maxCapacity': 200,
        'monthlyFeeEur': 18.0,
        'memberCount': 120,
        'currentOccupancy': 35,
        'myRole': 'ADMIN',
        'myMembershipStatus': 'ACTIVE',
        'myDepartment': 'Ingeniería',
        'myShareWellnessAggregate': true,
        'includedFeatures': ['HR_ANALYTICS', 'WALLBOARD', 'MULTI_LOCATION'],
      });
      expect(org.tagline, 'Salud para tu equipo');
      expect(org.isDemo, isTrue);
      expect(org.effectiveTier, 'ENTERPRISE');
      expect(org.maxStaff, 100);
      expect(org.isTrialActive, isTrue);
      expect(org.hasFeature('HR_ANALYTICS'), isTrue);
      expect(org.memberLabel, 'Empleados');
      expect(org.kpiMode, 'WELLBEING');
      expect(org.myShareWellnessAggregate, isTrue);

      final checkIn = CheckInResult.fromJson({
        'accessGranted': true,
        'action': 'CHECK_IN',
        'alreadyCheckedIn': false,
        'message': 'Bienvenido',
        'memberUserId': 5,
        'memberName': 'Laura',
        'planName': 'VIP',
        'membershipStatus': 'ACTIVE',
        'method': 'KIOSK',
        'checkedInAt': '2026-12-04T09:15:00',
        'currentOccupancy': 72,
        'maxCapacity': 80,
        'occupancyPercent': 90,
        'capacityWarning': true,
        'currentStreak': 12,
        'churnRiskLevel': 'LOW',
        'churnAlert': 'Racha excelente',
      });
      expect(checkIn.occupancyPercent, 90);
      expect(checkIn.capacityWarning, isTrue);
      expect(checkIn.currentStreak, 12);

      final wallboard = WallboardData.fromJson({
        'organizationId': 7,
        'name': 'Titan Arena',
        'liveOccupancy': 28,
        'maxCapacity': 80,
        'occupancyPercent': 35,
        'checkInsToday': 64,
        'bossFight': {
          'bossId': 9,
          'name': 'Coloso',
          'title': 'Titán',
          'theme': 'FIRE',
          'currentHp': 25000,
          'maxHp': 50000,
          'hpPercent': 50.0,
          'defeated': false,
          'clubTotalDamage': 12500,
          'recentClubHits': [
            {
              'id': 1,
              'bossId': 9,
              'bossName': 'Coloso',
              'bossCurrentHp': 25000,
              'bossMaxHp': 50000,
              'bossDefeated': false,
              'justDefeated': false,
              'userId': 5,
              'username': 'laura',
              'damage': 1500,
              'critical': true,
              'verifiedBonus': true,
              'readinessBuff': true,
              'rewardXp': 120,
              'headline': 'Golpe crítico',
            }
          ],
        },
      });
      expect(wallboard.bossFight?.hpFraction, 0.5);
      expect(wallboard.bossFight?.recentClubHits.single.rewardXp, 120);
      expect(wallboard.bossFight?.recentClubHits.single.readinessBuff, isTrue);

      final hr = HrDashboard.fromJson({
        'organizationId': 7,
        'organizationName': 'Titan Corp',
        'kAnonymityThreshold': 5,
        'totalEmployees': 80,
        'activeEmployees14d': 62,
        'activeParticipationPct': 77.5,
        'optedInEmployees': 50,
        'optInRatePct': 62.5,
        'optedInWithWellbeingLogs30d': 44,
        'orgWellbeingSuppressed': false,
        'avgSleepHours': 7.4,
        'avgReadinessScore': 81.2,
        'totalSteps30d': 18500000,
        'avgDailySteps': 8200.5,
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
          }
        ],
        'roi': {
          'coveredEmployees': 80,
          'dailyAbsenteeismCostEur': 180,
          'baselineAbsenteeismDaysPerEmployee': 9.5,
          'estimatedAbsenteeismReductionPct': 18.0,
          'estimatedDaysSavedPerYear': 136.8,
          'estimatedAnnualSavingsEur': 24624.0,
          'annualPlatformCostEur': 5990.0,
          'netAnnualValueEur': 18634.0,
          'roiMultiple': 4.11,
          'methodologyNote': 'Estimación basada en participación',
        },
      });
      expect(hr.departments.single.suppressed, isTrue);
      expect(hr.departments.single.avgSleepHours, isNull);
      expect(hr.roi?.roiMultiple, closeTo(4.11, 0.001));

      final standing = DepartmentChallengeStanding.fromJson({
        'position': 1,
        'department': 'Producto',
        'participants': 14,
        'totalScore': 142000,
        'averageScorePerParticipant': 10142.8,
      });
      expect(standing.position, 1);

      final plan = SubscriptionPlan.fromJson({
        'tier': 'PRO',
        'name': 'Club Pro',
        'tagline': 'Todo para crecer',
        'monthlyPriceEur': 249,
        'annualPriceEur': 2490,
        'annualSavingsPct': 17,
        'maxMemberSeats': 500,
        'maxStaffSeats': 15,
        'features': ['COACHING_CRM'],
        'featureLabels': ['CRM de Entrenadores'],
        'recommended': true,
      });
      expect(plan.recommended, isTrue);

      final quote = QuoteRequest.fromJson({
        'id': 3,
        'orgType': 'CHAIN',
        'requestedTier': 'ENTERPRISE',
        'billingCycle': 'ANNUAL',
        'estimatedSeats': 1500,
        'locationsCount': 4,
        'companyName': 'Iron Chain',
        'contactName': 'Marta',
        'contactEmail': 'marta@iron.es',
        'estimatedMonthlyEur': 599,
        'estimatedAnnualEur': 5990,
        'status': 'PENDING',
      });
      expect(quote.locationsCount, 4);

      final event = OrgLiveEvent.fromJson({
        'organizationId': 7,
        'eventType': 'CHECK_IN',
        'summary': 'Laura entró al club',
        'liveOccupancy': 29,
        'occupancyPercent': 36,
      });
      expect(event.liveOccupancy, 29);
    });

    test('parses Coaching CRM models, Routine coach fields, Workout routineId, Wellness & Challenge', () {
      final dossier = ClientDossier.fromJson({
        'organizationId': 1,
        'userId': 10,
        'username': 'diego',
        'displayName': 'Diego Ruiz',
        'membershipStatus': 'ACTIVE',
        'assignedCoachUserId': 2,
        'assignedCoachName': 'Coach Sofía',
        'targetWorkoutsPerWeek': 4,
        'targetWeightKg': 82.5,
        'targetCalories': 2800,
        'targetProteinG': 170,
        'wellnessConsentGranted': true,
        'recentWorkouts': [
          {'id': 50, 'totalVolume': 12500, 'totalSets': 18, 'exerciseCount': 5, 'routineId': 8},
        ],
        'assignedRoutines': [
          {
            'routine': {
              'id': 8,
              'creatorId': 2,
              'creatorUsername': 'sofia',
              'name': 'Fuerza 4D',
              'assignedByUserId': 2,
              'assignedByName': 'Coach Sofía',
              'assignedByOrgId': 1,
              'assignedByOrgName': 'Titan Arena',
              'sourceRoutineId': 3,
              'coachNote': 'Sube 2.5kg en semana 3',
              'targetDaysPerWeek': 4,
              'assignedAt': '2026-12-01T10:00:00',
              'organizationId': 1,
              'isClubTemplate': false,
              'exercises': [],
            },
            'targetDaysPerWeek': 4,
            'completedThisWeek': 3,
            'completedLast30d': 14,
            'weeklyAdherencePct': 75,
          },
        ],
        'notes': [
          {
            'id': 9,
            'organizationId': 1,
            'clientUserId': 10,
            'clientName': 'Diego',
            'authorUserId': 2,
            'authorName': 'Sofía',
            'category': 'TECHNIQUE',
            'visibility': 'SHARED_WITH_CLIENT',
            'content': 'Buena profundidad en sentadilla',
            'pinned': true,
          },
        ],
        'recentNudges': [
          {
            'id': 4,
            'organizationId': 1,
            'clientUserId': 10,
            'senderUserId': 2,
            'senderName': 'Sofía',
            'nudgeType': 'PRAISE',
            'message': '¡Gran semana!',
          },
        ],
      });
      expect(dossier.assignedRoutines.single.routine.isCoachAssigned, isTrue);
      expect(dossier.assignedRoutines.single.weeklyAdherencePct, 75);
      expect(dossier.recentWorkouts.single.routineId, 8);
      expect(dossier.notes.single.isSharedWithClient, isTrue);
      expect(dossier.recentNudges.single.nudgeType, 'PRAISE');

      final set = WorkoutSet.fromJson({
        'id': 1,
        'exerciseId': 2,
        'setNumber': 1,
        'weight': 100,
        'reps': 5,
        'rpe': 8.4,
      });
      expect(set.rpe, isA<double>());
      expect(set.rpe, closeTo(8.4, 0.001));

      final wellness = DailyWellness.fromJson({
        'date': '2026-12-04',
        'sorenessLevel': 2,
        'wellbeingCheckInLogged': true,
        'wellnessXpEarnedToday': 40,
      });
      expect(wellness.sorenessLevel, 2);
      expect(wellness.wellbeingCheckInLogged, isTrue);
      expect(wellness.wellnessXpEarnedToday, 40);

      final challenge = Challenge.fromJson({
        'id': 11,
        'title': 'Reto Pasos',
        'organizationId': 7,
        'organizationName': 'Titan Corp',
        'teamMode': 'DEPARTMENT',
        'targetValue': 100000,
        'rewardXp': 250,
        'rewardClaimed': true,
      });
      expect(challenge.isDepartmentTeamMode, isTrue);
      expect(challenge.targetValue, 100000.0);
      expect(challenge.rewardXp, 250);
    });

    test('hardened fromJson tolerates empty/partial payloads without throwing TypeError', () {
      expect(() => OrganizationSummary.fromJson(const {}), returnsNormally);
      expect(() => OrganizationDetail.fromJson(const {}), returnsNormally);
      expect(() => B2bDashboard.fromJson(const {}), returnsNormally);
      expect(() => CoachingRoster.fromJson(const {}), returnsNormally);
      expect(() => ClientDossier.fromJson(const {}), returnsNormally);
      expect(() => CoachingAnalytics.fromJson(const {}), returnsNormally);
      expect(() => MyCoachingPlan.fromJson(const {}), returnsNormally);
      expect(() => BossFight.fromJson(const {}), returnsNormally);
      expect(() => Recovery.fromJson(const {}), returnsNormally);
      expect(() => WellnessOverview.fromJson(const {}), returnsNormally);
      expect(() => CoachMessage.fromJson(const {}), returnsNormally);
      expect(() => Workout.fromJson(const {}), returnsNormally);
      expect(() => Routine.fromJson(const {}), returnsNormally);
    });
  });

  group('4. Repository HTTP wiring & client-local Wellness dates', () {
    test('OrganizationRepository & CoachingRepository hit exact endpoints, verbs and ResponseType.plain', () async {
      final adapter = _RecordingAdapter((opts) {
        if (opts.path.contains('/export/') || opts.path.contains('/hr-report/export')) {
          return _plain('col1,col2\n1,2');
        }
        if (opts.path.endsWith('/plans') ||
            opts.path.endsWith('/quotes') && opts.method == 'GET' ||
            opts.path.endsWith('/sites') && opts.method == 'GET' ||
            opts.path.endsWith('/departments/leaderboard') ||
            opts.path.endsWith('/challenges') && opts.method == 'GET' ||
            opts.path.endsWith('/department-leaderboard') ||
            opts.path.endsWith('/notes') && opts.method == 'GET' ||
            opts.path.endsWith('/templates') && opts.method == 'GET') {
          return _json([]);
        }
        return _json({});
      });
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost:8080/api'))
        ..httpClientAdapter = adapter;

      final orgRepo = OrganizationRepository(dio);
      await orgRepo.getPlans();
      await orgRepo.createQuote(
        orgType: 'GYM',
        requestedTier: 'PRO',
        estimatedSeats: 300,
        companyName: 'Gym SA',
        contactName: 'Ana',
        contactEmail: 'ana@gym.es',
      );
      await orgRepo.getQuotes(5);
      await orgRepo.joinPublicOrganization(5, department: 'Ventas');
      await orgRepo.checkOut(5, passCode: 'ABC');
      await orgRepo.removeMember(5, 11);
      await orgRepo.transferOwnership(5, 11);
      await orgRepo.getWallboard(5);
      final csv = await orgRepo.exportKpiCsv(5);
      final html = await orgRepo.exportExecutiveReportHtml(5);
      await orgRepo.startTrial(5, 'PRO');
      await orgRepo.updateMyMembership(5, shareWellnessAggregate: true);
      await orgRepo.getDepartmentLeaderboard(5);
      await orgRepo.getOrgChallenges(5);
      await orgRepo.createOrgChallenge(
        5,
        title: 'Pasos',
        description: 'Reto',
        targetMetric: 'total_steps',
        teamMode: 'DEPARTMENT',
      );
      await orgRepo.getChallengeDepartmentLeaderboard(5, 9);
      await orgRepo.getHrDashboard(5);
      await orgRepo.updateHrSettings(5, hrDailyAbsenteeismCostEur: 200);
      await orgRepo.exportHrReport(5, format: 'csv');
      await orgRepo.getSites(5);
      await orgRepo.createSite(5, name: 'Sede Sur', siteLabel: 'Sur');

      expect(csv, 'col1,col2\n1,2');
      expect(html, 'col1,col2\n1,2');

      final coachRepo = CoachingRepository(dio);
      await coachRepo.getRoster(5, coachUserId: 2, filter: 'AT_RISK', search: 'ana');
      await coachRepo.assignCoach(5, 10, coachUserId: 2);
      await coachRepo.getClientDossier(5, 10);
      await coachRepo.updateClientGoals(5, 10, targetWorkoutsPerWeek: 4);
      await coachRepo.getNotes(5, clientUserId: 10);
      await coachRepo.createNote(5, clientUserId: 10, content: 'Nota');
      await coachRepo.updateNote(5, 99, pinned: true);
      await coachRepo.deleteNote(5, 99);
      await coachRepo.sendNudge(5, 10, message: 'Ánimo');
      await coachRepo.getTemplates(5);
      await coachRepo.createTemplate(5, {'name': 'Plantilla'});
      await coachRepo.getAnalytics(5);
      await coachRepo.updateCoachProfile(5, 2, coachSpecialty: 'Fuerza', coachingCapacity: 25);
      await coachRepo.getMyPlan(5);

      final kpiReq = adapter.requests.firstWhere((r) => r.path == '/organizations/5/export/kpi.csv');
      expect(kpiReq.responseType, ResponseType.plain);
      final htmlReq = adapter.requests
          .firstWhere((r) => r.path == '/organizations/5/export/executive-report.html');
      expect(htmlReq.responseType, ResponseType.plain);
      final rosterReq =
          adapter.requests.firstWhere((r) => r.path == '/organizations/5/coaching/roster');
      expect(rosterReq.queryParameters['filter'], 'AT_RISK');
      expect(rosterReq.queryParameters['search'], 'ana');
    });

    test('WellnessRepository sends client-local date & sorenessLevel; WorkoutRepository sends routineId', () async {
      final adapter = _RecordingAdapter((_) => _json({'id': 1, 'userId': 1, 'today': {}}));
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost:8080/api'))
        ..httpClientAdapter = adapter;

      final wellness = WellnessRepository(dio);
      await wellness.getToday();
      await wellness.updateMetrics(sorenessLevel: 3, sleepHours: 8.0);
      await wellness.addMeal(mealType: 'LUNCH', name: 'Pollo', calories: 550);

      final todayStr = WellnessRepository.localToday();
      expect(adapter.requests[0].queryParameters['date'], todayStr);
      expect((adapter.requests[1].data as Map)['date'], todayStr);
      expect((adapter.requests[1].data as Map)['sorenessLevel'], 3);
      expect((adapter.requests[2].data as Map)['date'], todayStr);

      final workouts = WorkoutRepository(dio);
      await workouts.startWorkout(isLive: true, routineId: 42);
      expect((adapter.requests[3].data as Map)['routineId'], 42);
    });
  });

  group('5. Riverpod null-user logout safety, activeBrand & WorkoutSession auto-regulation', () {
    test('null currentUserIdProvider returns empty cleanly and skips CoachChatNotifier load()', () async {
      var httpCalls = 0;
      final adapter = _RecordingAdapter((_) {
        httpCalls++;
        return _json([]);
      });
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost:8080/api'))
        ..httpClientAdapter = adapter;
      final countingCoach = _CountingCoachRepo()..failDelete = true;

      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWithValue(null),
        dioProvider.overrideWithValue(dio),
        coachRepositoryProvider.overrideWithValue(countingCoach),
      ]);
      addTearDown(container.dispose);

      expect(await container.read(myOrganizationsProvider.future), isEmpty);
      expect(await container.read(orgDirectoryProvider.future), isEmpty);
      expect(await container.read(clubPlansProvider.future), isEmpty);
      expect(await container.read(badgesProvider.future), isEmpty);
      expect(await container.read(myRanksProvider.future), isEmpty);
      expect(await container.read(friendsListProvider.future), isEmpty);
      expect(await container.read(conversationsProvider.future), isEmpty);
      expect(await container.read(myRoutinesProvider.future), isEmpty);
      expect(await container.read(bossHistoryProvider.future), isEmpty);
      expect(await container.read(workoutHistoryProvider(0).future), isEmpty);
      expect(await container.read(coachConversationsProvider.future), isEmpty);
      expect((await container.read(feedProvider(0).future)).content, isEmpty);
      expect(await container.read(coachingTemplatesProvider(1).future), isEmpty);
      expect(await container.read(orgSitesProvider(1).future), isEmpty);

      final chatState = container.read(coachChatProvider);
      await Future<void>.delayed(Duration.zero);
      expect(chatState.hasError, isFalse);
      expect(countingCoach.getMessagesCalls, 0);
      expect(countingCoach.getConversationsCalls, 0);
      expect(httpCalls, 0);

      // Verify deleteConversation surfaces error cleanly
      final deleted = await container.read(coachChatProvider.notifier).deleteConversation(7);
      expect(deleted, isFalse);
      expect(
        container.read(coachChatProvider.notifier).lastDeleteError,
        'No tienes permiso para borrar esta conversación',
      );
    });

    test('selectedOrganizationIdProvider resets on account switch and activeBrandProvider reflects active club', () async {
      final uidState = StateProvider<int?>((_) => 1);
      final org1 = OrganizationSummary.fromJson({
        'id': 10,
        'name': 'Gold Club',
        'slug': 'gold-club',
        'orgType': 'GYM',
        'inviteCode': 'GYM-GOLD',
        'brandColor': '#FFC53D',
        'secondaryColor': '#22D39B',
      });

      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWith((ref) => ref.watch(uidState)),
        myOrganizationsProvider.overrideWith((ref) async {
          final uid = ref.watch(currentUserIdProvider);
          if (uid == null) return const [];
          return [org1];
        }),
      ]);
      addTearDown(container.dispose);

      await container.read(myOrganizationsProvider.future);
      container.read(selectedOrganizationIdProvider.notifier).state = 10;
      expect(container.read(selectedOrganizationIdProvider), 10);

      final brand = container.read(activeBrandProvider);
      expect(brand.isWhiteLabeled, isTrue);
      expect(brand.clubName, 'Gold Club');
      expect(brand.onPrimary, AppTheme.background);

      // Simulate logout -> resets selectedOrganizationId and reverts brand to CarviGym default
      container.read(uidState.notifier).state = null;
      await Future<void>.delayed(Duration.zero);
      expect(container.read(selectedOrganizationIdProvider), isNull);
      expect(container.read(activeBrandProvider).isWhiteLabeled, isFalse);
      expect(container.read(activeBrandProvider).clubName, 'CarviGym');
    });

    test('WorkoutSession.suggestion auto-regulates bodyweight, low readiness and Deload Shield', () {
      final session = WorkoutSession(
        workout: Workout(id: 1, userId: 1),
        plan: const [],
        history: {
          1: [ProgressionData(date: '2026-12-01T10:00:00', weight: 0.0, reps: 10, estimated1RM: 0)],
          2: [ProgressionData(date: '2026-12-01T10:00:00', weight: 100.0, reps: 10, estimated1RM: 133)],
        },
        ranksBefore: null,
        badgesBefore: null,
      );

      // Bodyweight (0 kg) must NEVER suggest +1 kg; adds +1 rep instead
      expect(session.suggestion(1), (weight: 0.0, reps: 11));
      // Normal progression on loaded lift (>= 8 reps -> +2.5 kg)
      expect(session.suggestion(2), (weight: 102.5, reps: 10));
      // Low readiness (< 55) holds load instead of pushing overload
      expect(session.suggestion(2, readinessScore: 48), (weight: 100.0, reps: 10));
      // Very low readiness (< 40) trims -5%
      expect(session.suggestion(2, readinessScore: 35), (weight: 95.0, reps: 10));
      // Deload Shield active trims -15% cleanly
      expect(session.suggestion(2, deloadShieldActive: true), (weight: 85.0, reps: 10));
      // Bodyweight during Deload Shield stays at 0 kg
      expect(session.suggestion(1, deloadShieldActive: true), (weight: 0.0, reps: 9));
    });
  });

  group('6. Adaptive Desktop Shell, Branded Primitives, GoRouter & Flagship Scaffolds', () {
    testWidgets('HomeScreen renders frosted Desktop Sidebar at 1280px and BottomBar at 390px', (tester) async {
      Widget buildRouterApp(String initialLoc) {
        final router = GoRouter(
          initialLocation: initialLoc,
          routes: [
            ShellRoute(
              builder: (_, __, child) => HomeScreen(child: child),
              routes: [
                GoRoute(path: '/', builder: (_, __) => const Center(child: Text('HomeBody'))),
                GoRoute(path: '/wellness', builder: (_, __) => const Center(child: Text('WellnessBody'))),
                GoRoute(
                  path: '/club/:orgId/coaching/client/:userId',
                  builder: (_, __) => const Center(child: Text('DossierBody')),
                ),
              ],
            ),
          ],
        );
        return ProviderScope(
          overrides: [currentUserIdProvider.overrideWithValue(null)],
          child: MaterialApp.router(
            theme: AppTheme.buildDarkTheme(
              brand: BrandTheme.fromColors(
                primary: const Color(0xFFFFC53D),
                secondary: const Color(0xFF22D39B),
                isWhiteLabeled: true,
                clubName: 'Titan Elite',
              ),
            ),
            routerConfig: router,
          ),
        );
      }

      // Desktop 1280x800 -> left sidebar visible with shortcuts
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildRouterApp('/'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('TITAN ELITE'), findsOneWidget);
      expect(find.text('Entrenar'), findsOneWidget);
      expect(find.text('Clubs & B2B'), findsOneWidget);
      expect(find.text('Spotter IA'), findsOneWidget);
      expect(find.text('Nutrición & Wellness'), findsOneWidget);
      expect(find.text('Boss Fight'), findsOneWidget);
      expect(find.text('Coach IA'), findsOneWidget);
      expect(find.text('Carta 3D'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Mobile 390x844 on /wellness -> bottom bar hidden cleanly
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpWidget(buildRouterApp('/wellness'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('WellnessBody'), findsOneWidget);
      expect(find.text('Inicio'), findsNothing);
      expect(tester.takeException(), isNull);

      // Mobile 390x844 on /club/1/coaching/client/2 -> bottom bar hidden cleanly
      await tester.pumpWidget(buildRouterApp('/club/1/coaching/client/2'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('DossierBody'), findsOneWidget);
      expect(find.text('Inicio'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('Branded primitives & AuroraBackground respect BrandTheme and disableAnimations', (tester) async {
      final goldBrand = BrandTheme.fromColors(
        primary: const Color(0xFFFFC53D),
        secondary: const Color(0xFF22D39B),
        isWhiteLabeled: true,
        clubName: 'Gold Gym',
      );
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(1440, 900), disableAnimations: true),
          child: MaterialApp(
            theme: AppTheme.buildDarkTheme(brand: goldBrand),
            home: Scaffold(
              body: AuroraBackground(
                child: ResponsiveContainer.dashboard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SectionHeader('Sección', action: 'Ver más', onAction: () {}),
                      GradientButton(label: 'Guardar', icon: Icons.check, onPressed: () {}),
                      const SizedBox(height: 12),
                      const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconBadge(Icons.bolt_rounded),
                          SizedBox(width: 12),
                          ProgressRing(value: 0.7, size: 64, stroke: 6),
                          SizedBox(width: 12),
                          LevelBadge(12),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const XpBar(0.65),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      final btnText = tester.widget<Text>(find.text('Guardar'));
      expect(btnText.style?.color, AppTheme.background);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('GoRouter redirects malformed kiosk/wallboard/dossier route params safely to /club', (tester) async {
      final container = ProviderContainer(overrides: [
        authStateProvider.overrideWith((ref) => _StaticLoggedInAuth(ref)),
        myOrganizationsProvider.overrideWith((ref) async => const []),
        orgDirectoryProvider.overrideWith((ref) async => const []),
      ]);
      addTearDown(container.dispose);

      final router = container.read(routerProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: AppTheme.darkTheme,
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      router.go('/club/not-an-id/kiosk');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(router.routerDelegate.currentConfiguration.uri.path, '/club');

      router.go('/club/abc/wallboard');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(router.routerDelegate.currentConfiguration.uri.path, '/club');

      router.go('/club/1/coaching/client/bad');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(router.routerDelegate.currentConfiguration.uri.path, '/club');

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('ReceptionKioskScreen, GymWallboardScreen and ClientDossierScreen render cleanly', (tester) async {
      final org = OrganizationSummary.fromJson({
        'id': 1,
        'name': 'Titan Arena',
        'slug': 'titan',
        'orgType': 'GYM',
        'myRole': 'OWNER',
        'membershipStatus': 'ACTIVE',
        'inviteCode': 'GYM-1',
        'currentOccupancy': 18,
        'maxCapacity': 80,
      });
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('kiosk-scope'),
          overrides: [
            organizationDetailProvider.overrideWith(
              (ref, id) async => OrganizationDetail(
                organization: org,
                occupancyPercent: 22,
                checkInsToday: 40,
                upcomingClasses: const [],
                announcements: const [],
                leaderboard: const [],
              ),
            ),
            wallboardProvider.overrideWith(
              (ref, id) async => WallboardData.fromJson({
                'organizationId': 1,
                'name': 'Titan Arena',
                'liveOccupancy': 18,
                'maxCapacity': 80,
                'occupancyPercent': 22,
                'checkInsToday': 40,
              }),
            ),
            clientDossierProvider.overrideWith(
              (ref, p) async => ClientDossier.fromJson({
                'organizationId': 1,
                'userId': 2,
                'username': 'sofia',
                'displayName': 'Sofía López',
                'membershipStatus': 'ACTIVE',
              }),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const ReceptionKioskScreen(orgId: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('TITAN ARENA'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('wallboard-scope'),
          overrides: [
            wallboardProvider.overrideWith(
              (ref, id) async => WallboardData.fromJson({
                'organizationId': 1,
                'name': 'Titan Arena',
                'liveOccupancy': 18,
                'maxCapacity': 80,
                'occupancyPercent': 22,
                'checkInsToday': 40,
              }),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const GymWallboardScreen(orgId: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('TITAN ARENA'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('dossier-scope'),
          overrides: [
            clientDossierProvider.overrideWith(
              (ref, p) async => ClientDossier.fromJson({
                'organizationId': 1,
                'userId': 2,
                'username': 'sofia',
                'displayName': 'Sofía López',
                'membershipStatus': 'ACTIVE',
              }),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const ClientDossierScreen(orgId: 1, userId: 2),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sofía López'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });
  });

  group('7. Deep Review Regression & Edge-Case Verification', () {
    test('BrandTheme normalizes translucent hex to opaque & passes 25/50/75% checks on extreme pairs', () {
      final translucent = BrandTheme.fromColors(
        primary: parseHexColor('#40FF8A00'),
        secondary: parseHexColor('#2000D9FF'),
        isWhiteLabeled: true,
        clubName: 'Alpha Club',
      );
      expect(translucent.primary.a, 1.0);
      expect(translucent.secondary.a, 1.0);
      expect(contrastRatio(translucent.onPrimary, translucent.primary), greaterThanOrEqualTo(4.4));

      const extremePairs = [
        (Color(0xFFFF0000), Color(0xFF00FFFF)),
        (Color(0xFF0000FF), Color(0xFFFFFF00)),
        (Color(0xFF000000), Color(0xFFFFFFFF)),
        (Color(0xFFE11D48), Color(0xFF22D39B)),
      ];
      for (final (p, s) in extremePairs) {
        final brand = BrandTheme.fromColors(
          primary: p,
          secondary: s,
          isWhiteLabeled: true,
          clubName: 'Extreme Club',
        );
        final stops = brand.brandGradient.colors;
        for (var i = 0; i < stops.length; i++) {
          expect(contrastRatio(brand.onBrandGradient, stops[i]), greaterThanOrEqualTo(4.4));
          if (i + 1 < stops.length) {
            for (final t in const [0.25, 0.5, 0.75]) {
              final sample = Color.lerp(stops[i], stops[i + 1], t)!;
              expect(
                contrastRatio(brand.onBrandGradient, sample),
                greaterThanOrEqualTo(4.4),
                reason: 'pair ($p, $s) at t=$t failed contrast',
              );
            }
          }
        }
      }
    });

    test('SpanishLabels covers backend STAFF/PENDING churn, WELLNESS/CROSS_TRAINING classes, SELF check-in & NEW quotes', () {
      expect(SpanishLabels.churnRiskLabel('STAFF'), 'Equipo');
      expect(SpanishLabels.churnRiskLabel('PENDING'), 'Pendiente');
      expect(SpanishLabels.classCategoryLabel('WELLNESS'), 'Bienestar');
      expect(SpanishLabels.classCategoryLabel('CROSS_TRAINING'), 'CrossTraining');
      expect(SpanishLabels.checkInMethodLabel('SELF'), 'Auto check-in');
      expect(SpanishLabels.quoteStatusLabel('NEW'), 'Nueva');

      final streak = Streak.fromJson({
        'currentStreak': 6,
        'longestStreak': 10,
        'multiplier': 1.15,
        'frozenByWellness': true,
      });
      expect(streak.frozenByWellness, isTrue);
      expect(QuoteRequest.fromJson(const {}).status, 'NEW');

      // Every remaining model file tolerates empty / malformed payloads cleanly
      expect(() => UserProfile.fromJson(const {}), returnsNormally);
      expect(() => UserSummary.fromJson(const {}), returnsNormally);
      expect(() => Friend.fromJson(const {}), returnsNormally);
      expect(() => Progress.fromJson(const {'level': 'bad', 'recentEvents': ['x']}), returnsNormally);
      expect(() => XpAward.fromJson(const {'items': [123]}), returnsNormally);
      expect(() => LeagueTable.fromJson(const {'standings': ['bad']}), returnsNormally);
      expect(() => Wrapped.fromJson(const {'topMuscles': ['bad'], 'records': [1]}), returnsNormally);
      expect(() => UserRank.fromJson(const {}), returnsNormally);
      expect(() => LeaderboardEntry.fromJson(const {}), returnsNormally);
      expect(() => Post.fromJson(const {}), returnsNormally);
      expect(() => Comment.fromJson(const {}), returnsNormally);
      expect(() => ChatMessage.fromJson(const {}), returnsNormally);
      expect(() => Conversation.fromJson(const {}), returnsNormally);
      expect(() => Exercise.fromJson(const {}), returnsNormally);
      expect(() => AuthResponse.fromJson(const {}), returnsNormally);
    });

    test('OrganizationRepository.uploadLogo sends multipart file with PNG MIME & updateSubscription omits blank pattern fields', () async {
      final adapter = _RecordingAdapter((_) => _json({
            'id': 5,
            'name': 'Titan',
            'slug': 'titan',
            'orgType': 'GYM',
            'inviteCode': 'GYM-5',
            'logoUrl': '/uploads/logos/5.png',
          }));
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost:8080/api'))
        ..httpClientAdapter = adapter;
      final repo = OrganizationRepository(dio);

      final pngBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00]);
      final xfile = XFile.fromData(pngBytes, name: 'logo.png');
      final updated = await repo.uploadLogo(5, xfile);
      expect(updated.logoUrl, '/uploads/logos/5.png');

      final uploadReq = adapter.requests.first;
      expect(uploadReq.method, 'POST');
      expect(uploadReq.path, '/organizations/5/logo');
      expect(uploadReq.data, isA<FormData>());
      final formData = uploadReq.data as FormData;
      expect(formData.files.single.key, 'file');
      expect(formData.files.single.value.contentType?.mimeType, 'image/png');

      await repo.updateSubscription(
        5,
        brandColor: '   ',
        secondaryColor: '',
        billingEmail: '',
        billingCycle: '',
        tagline: 'Fuerza real',
      );
      final subBody = adapter.requests[1].data as Map<String, dynamic>;
      expect(subBody.containsKey('brandColor'), isFalse);
      expect(subBody.containsKey('secondaryColor'), isFalse);
      expect(subBody.containsKey('billingEmail'), isFalse);
      expect(subBody.containsKey('billingCycle'), isFalse);
      expect(subBody['tagline'], 'Fuerza real');
    });

    test('ActiveWorkoutNotifier.start(routine:) forwards routineId, loads readiness/deload asynchronously & finish() invalidates org/wellness/coaching providers', () async {
      final adapter = _RecordingAdapter((opts) {
        if (opts.path == '/workouts/active') return _plain('', 204);
        if (opts.path == '/workouts' && opts.method == 'POST') {
          return _json({
            'id': 99,
            'userId': 1,
            'startedAt': '2026-12-04T10:00:00',
            'isLive': true,
            'routineId': (opts.data as Map)['routineId'],
            'sets': [],
          }, 201);
        }
        if (opts.path == '/workouts/99/finish' && opts.method == 'PUT') {
          return _json({
            'id': 99,
            'userId': 1,
            'startedAt': '2026-12-04T10:00:00',
            'finishedAt': '2026-12-04T10:45:00',
            'routineId': 42,
            'sets': [],
          });
        }
        if (opts.path == '/workouts/exercises/history') {
          return _json({
            '7': [
              {
                'workoutId': 501,
                'date': '2026-12-01T10:00:00',
                'bestWorking1RM': 126.7,
                'workingVolume': 800.0,
                'sets': [
                  {
                    'id': 1,
                    'setNumber': 1,
                    'weight': 100.0,
                    'reps': 8,
                    'setType': 'NORMAL',
                    'estimated1RM': 126.7,
                  },
                ],
              },
            ],
          });
        }
        if (opts.path == '/rankings/me' || opts.path == '/gamification/badges') {
          return _json([]);
        }
        if (opts.path == '/gamification/streak') {
          return _json({'currentStreak': 4, 'longestStreak': 8, 'multiplier': 1.1});
        }
        return _json({});
      });
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost:8080/api'))
        ..httpClientAdapter = adapter;

      var wellnessLoads = 0;
      var myOrgsLoads = 0;
      var orgDetailLoads = 0;
      var b2bLoads = 0;
      var myPlanLoads = 0;

      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWithValue(1),
        dioProvider.overrideWithValue(dio),
        wellnessOverviewProvider.overrideWith((ref) async {
          wellnessLoads++;
          return WellnessOverview.fromJson({
            'today': {'date': '2026-12-04', 'readinessScore': 35},
            'meals': [],
            'recentDays': [],
          });
        }),
        recoveryProvider.overrideWith((ref) async => Recovery.fromJson({
              'overall': 45,
              'muscles': [],
              'biomechanics': {'deloadShieldActive': true},
            })),
        myOrganizationsProvider.overrideWith((ref) async {
          myOrgsLoads++;
          return const [];
        }),
        organizationDetailProvider.overrideWith((ref, id) async {
          orgDetailLoads++;
          return OrganizationDetail.fromJson({'organization': {'id': id}});
        }),
        b2bDashboardProvider.overrideWith((ref, id) async {
          b2bLoads++;
          return B2bDashboard.fromJson({'organization': {'id': id}});
        }),
        myCoachingPlanProvider.overrideWith((ref, id) async {
          myPlanLoads++;
          return MyCoachingPlan.fromJson({'organizationId': id});
        }),
      ]);
      addTearDown(container.dispose);

      // Keep autoDispose providers active so we can observe invalidation refetches
      final subOrgDetail = container.listen(organizationDetailProvider(5), (_, __) {});
      final subB2b = container.listen(b2bDashboardProvider(5), (_, __) {});
      final subPlan = container.listen(myCoachingPlanProvider(5), (_, __) {});
      addTearDown(() {
        subOrgDetail.close();
        subB2b.close();
        subPlan.close();
      });

      await container.read(myOrganizationsProvider.future);
      await container.read(organizationDetailProvider(5).future);
      await container.read(b2bDashboardProvider(5).future);
      await container.read(myCoachingPlanProvider(5).future);

      // Notice wellnessOverviewProvider & recoveryProvider were NOT pre-warmed!
      expect(wellnessLoads, 0);

      final routine = Routine(
        id: 42,
        creatorId: 1,
        creatorUsername: 'ana',
        name: 'Fuerza A',
        exercises: [
          RoutineExercise(
            exerciseId: 7,
            exerciseName: 'Press Banca',
            muscleGroup: 'CHEST',
            orderIndex: 0,
            targetSets: 3,
            targetReps: '8',
          ),
        ],
      );

      await container.read(activeWorkoutProvider.notifier).start(routine: routine);
      // Wait for non-blocking background readiness/deload/history hydration to settle.
      for (var i = 0; i < 20; i++) {
        final s = container.read(activeWorkoutProvider).valueOrNull;
        if (s != null && s.readinessScore != null && s.suggestion(7) != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      final startReq = adapter.requests.firstWhere((r) => r.path == '/workouts' && r.method == 'POST');
      expect((startReq.data as Map)['routineId'], 42);

      final session = container.read(activeWorkoutProvider).valueOrNull!;
      expect(session.workout.routineId, 42);
      expect(session.readinessScore, 35);
      expect(session.deloadShieldActive, isTrue);
      // Auto-regulates -15% from 100 kg WITHOUT passing override arguments!
      expect(session.suggestion(7), (weight: 85.0, reps: 8));
      expect(wellnessLoads, 1);

      await container.read(activeWorkoutProvider.notifier).finish();
      await container.read(wellnessOverviewProvider.future);
      await container.read(myOrganizationsProvider.future);
      await container.read(organizationDetailProvider(5).future);
      await container.read(b2bDashboardProvider(5).future);
      await container.read(myCoachingPlanProvider(5).future);

      expect(wellnessLoads, 2);
      expect(myOrgsLoads, 2);
      expect(orgDetailLoads, 2);
      expect(b2bLoads, 2);
      expect(myPlanLoads, 2);
    });

    testWidgets('allExercisesProvider & CompareScreen fire zero HTTP calls when logged out', (tester) async {
      var httpCalls = 0;
      final adapter = _RecordingAdapter((_) {
        httpCalls++;
        return _json([]);
      });
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost:8080/api'))
        ..httpClientAdapter = adapter;

      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWithValue(null),
        dioProvider.overrideWithValue(dio),
      ]);
      addTearDown(container.dispose);

      expect(await container.read(allExercisesProvider.future), isEmpty);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const CompareScreen(userId: 9),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(httpCalls, 0);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('ClubHubScreen switches selectedOrganizationIdProvider & live activeBrandProvider', (tester) async {
      final orgA = OrganizationSummary.fromJson({
        'id': 1,
        'name': 'Violet Gym',
        'slug': 'violet',
        'orgType': 'GYM',
        'inviteCode': 'GYM-V',
        'brandColor': '#7C5CFF',
        'secondaryColor': '#00D9FF',
      });
      final orgB = OrganizationSummary.fromJson({
        'id': 2,
        'name': 'Solar Studio',
        'slug': 'solar',
        'orgType': 'STUDIO',
        'inviteCode': 'STU-S',
        'brandColor': '#FFC53D',
        'secondaryColor': '#22D39B',
      });

      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWithValue(1),
        myOrganizationsProvider.overrideWith((ref) async => [orgA, orgB]),
        orgDirectoryProvider.overrideWith((ref) async => const []),
        organizationDetailProvider.overrideWith(
          (ref, id) async => OrganizationDetail(
            organization: id == 1 ? orgA : orgB,
            occupancyPercent: 25,
            checkInsToday: 10,
            upcomingClasses: const [],
            announcements: const [],
            leaderboard: const [],
          ),
        ),
      ]);
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const ClubHubScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(container.read(activeBrandProvider).clubName, 'Violet Gym');
      await tester.tap(find.text('Solar Studio'));
      await tester.pumpAndSettle();

      expect(container.read(selectedOrganizationIdProvider), 2);
      expect(container.read(activeBrandProvider).clubName, 'Solar Studio');
      expect(container.read(activeBrandProvider).onPrimary, AppTheme.background);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('CarviGymApp shows branded Java 21+ error/retry on local failure & non-blocking boot on mobile', (tester) async {
      // 1. Local server mode: pending splash -> failure with Java 21+ -> retry recovers
      final firstAttempt = Completer<bool>();
      var starts = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith((ref) => _StaticLoggedOutAuth(ref)),
          ],
          child: CarviGymApp(
            usesLocalServerOverride: true,
            ensureLocalServer: () {
              starts++;
              if (starts == 1) return firstAttempt.future;
              return Future<bool>.value(true);
            },
          ),
        ),
      );
      await tester.pump();
      expect(find.text('CARVIGYM'), findsOneWidget);
      expect(find.text('Iniciando el servidor de CarviGym...'), findsOneWidget);

      firstAttempt.complete(false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.textContaining('Java 21+'), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);

      await tester.tap(find.text('Reintentar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(starts, 2);
      expect(find.textContaining('Java 21+'), findsNothing);
      expect(tester.takeException(), isNull);

      // 2. Non-local (Android/mobile) mode: never blocks even if discovery hangs & survives saveHost error
      final hangingDiscovery = Completer<String?>();
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('mobile-boot'),
          overrides: [
            authStateProvider.overrideWith((ref) => _StaticLoggedOutAuth(ref)),
          ],
          child: CarviGymApp(
            usesLocalServerOverride: false,
            checkHostReachable: (_) async => false,
            discoverServer: () => hangingDiscovery.future,
            saveHost: (_) async => throw Exception('keystore unavailable'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // Immediately past boot splash despite hanging discovery!
      expect(find.text('Conectando con CarviGym...'), findsNothing);
      expect(tester.takeException(), isNull);

      // Completing discovery with a failing saveHost must not throw uncaught exceptions
      hangingDiscovery.complete('192.168.1.99:8080');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);

      // 3. Logged-in mobile reconnect switching host auto-invalidates active user providers
      var orgFetches = 0;
      final recoveredDiscovery = Completer<String?>();
      final container = ProviderContainer(overrides: [
        authStateProvider.overrideWith((ref) => _StaticLoggedInAuth(ref)),
        myOrganizationsProvider.overrideWith((ref) async {
          orgFetches++;
          return const [];
        }),
        routerProvider.overrideWithValue(
          GoRouter(
            initialLocation: '/',
            routes: [
              GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('LoggedInHome'))),
            ],
          ),
        ),
      ]);
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: CarviGymApp(
            key: const ValueKey('mobile-host-switch'),
            usesLocalServerOverride: false,
            checkHostReachable: (_) async => false,
            discoverServer: () => recoveredDiscovery.future,
            saveHost: (_) async {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('LoggedInHome'), findsOneWidget);
      final initialFetches = orgFetches;
      expect(initialFetches, greaterThanOrEqualTo(1));

      recoveredDiscovery.complete('192.168.1.77:8080');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(orgFetches, greaterThan(initialFetches));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });
  });
}

class _StaticLoggedInAuth extends AuthNotifier {
  _StaticLoggedInAuth(Ref ref) : super(ref, ref.read(authRepositoryProvider)) {
    state = AsyncValue.data(
      AuthResponse(accessToken: 't', refreshToken: 'r', userId: 1, username: 'ana'),
    );
  }
}

class _StaticLoggedOutAuth extends AuthNotifier {
  _StaticLoggedOutAuth(Ref ref) : super(ref, ref.read(authRepositoryProvider)) {
    state = const AsyncValue.data(null);
  }
}
