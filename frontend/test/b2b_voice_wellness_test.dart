import 'dart:io';
import 'package:carvigym/config/theme.dart';
import 'package:carvigym/features/form_coach/pose_analyzer.dart';
import 'package:carvigym/features/form_coach/spotter_voice_listener.dart';
import 'package:carvigym/features/form_coach/yuv_nv21_converter.dart';
import 'package:carvigym/models/organization.dart';
import 'package:carvigym/models/wellness.dart';
import 'package:carvigym/providers/organization_provider.dart';
import 'package:carvigym/providers/wellness_provider.dart';
import 'package:carvigym/repositories/coach_repository.dart';
import 'package:carvigym/screens/club/b2b_dashboard_screen.dart';
import 'package:carvigym/screens/club/club_hub_screen.dart';
import 'package:carvigym/screens/form_coach/form_scanner_screen.dart';
import 'package:carvigym/screens/wellness/wellness_screen.dart';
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

Future<void> _pumpPhone(WidgetTester tester, Widget child, List<Override> overrides) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(theme: AppTheme.darkTheme, home: child),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 3));
}

class _OfflineCoachRepo extends CoachRepository {
  _OfflineCoachRepo() : super(Dio());

  @override
  Future<({String reply, String source, String? suggestedAction})> spotterChat({
    required String question,
    required String exerciseName,
    required String profile,
    int? reps,
    int? formScore,
    double? primaryAngle,
    double? secondaryAngle,
    double? minAngleReached,
    double? currentVelocity,
    double? avgVelocity,
    double? velocityLossPct,
    int? estimatedRir,
    List<String> recentIssues = const [],
    List<String> recentExchanges = const [],
    CancelToken? cancelToken,
    Duration receiveTimeout = const Duration(milliseconds: 4500),
  }) async {
    throw DioException(requestOptions: RequestOptions(path: '/coach/spotter-chat'));
  }
}

void main() {
  setUpAll(() async {
    await _loadFonts();
    await initializeDateFormatting('es');
  });

  group('Spotter IA 2.0 anti-spam & two-way voice intelligence', () {
    test('emits sparse varied spokenEvents rather than spamming identical cues every frame', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat);
      final spoken = <String>[];
      int totalFrames = 0;

      for (double t = 0.0; t <= 12.0; t += 0.05) {
        totalFrames++;
        final snap = analyzer.processFrame(
          SyntheticPoseGenerator.generate(profile: FormProfile.squat, elapsedSeconds: t, simulateFlaw: false),
        );
        final text = snap.spokenEvent?.speakText;
        if (text != null && text.isNotEmpty) {
          spoken.add(text);
        }
      }

      expect(totalFrames, greaterThan(200));
      // Must NOT spam every frame — fewer than 12 utterances across 12 seconds (4 reps)
      expect(spoken.length, inInclusiveRange(3, 12));
      // Must vary phrasing instead of repeating the exact same sentence every rep
      expect(spoken.toSet().length, greaterThanOrEqualTo(3));
    });

    test('caps repeated flaw reminders per set while still counting reps aloud cleanly', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat);
      final postureSpoken = <String>[];
      final repEvents = <String>[];

      for (double t = 0.0; t <= 18.0; t += 0.05) {
        final snap = analyzer.processFrame(
          SyntheticPoseGenerator.generate(profile: FormProfile.squat, elapsedSeconds: t, simulateFlaw: true),
        );
        if (snap.spokenEvent != null && snap.spokenEvent!.cueKey.startsWith('posture_')) {
          postureSpoken.add(snap.spokenEvent!.speakText!);
        }
        if (snap.spokenEvent != null && snap.spokenEvent!.cueKey.startsWith('rep_')) {
          repEvents.add(snap.spokenEvent!.speakText!);
        }
      }

      expect(postureSpoken.length, lessThanOrEqualTo(2));
      // Every completed rep still gets counted even after corrective tips hit their cap
      expect(repEvents.length, greaterThanOrEqualTo(4));
    });

    test('recovers cleanly to ready on aborted micro-bend and on >3s out-of-frame gaps', () {
      final analyzer = FormAnalyzer(profile: FormProfile.squat);

      PoseFrame squatWithKneeAngle(double kneeDeg, int ts) {
        // Vertical lower leg (knee=(0.5,0.65), ankle=(0.5,0.85)) and thigh tilted so angle(hip,knee,ankle) == kneeDeg
        const knee = PosePoint(0.50, 0.65);
        const ankle = PosePoint(0.50, 0.85);
        // Angle from downward vector (0, 1) to thigh vector: kneeDeg in radians
        final rad = kneeDeg * 3.1415926535 / 180.0;
        const thighLen = 0.20;
        // Downward vector is (0, +1); rotate by rad -> (-sin(rad), cos(rad))
        // For kneeDeg=180 -> (0, -1) straight up; for kneeDeg=134 -> (-0.719, -0.695)
        final hip = PosePoint(
          knee.x - thighLen * (rad == 0 ? 0.0 : (kneeDeg == 180 ? 0.0 : (kneeDeg < 180 ? 0.72 : 0.0))),
          knee.y - thighLen * (kneeDeg == 180 ? 1.0 : 0.70),
        );
        final shoulder = PosePoint(hip.x, hip.y - 0.22);
        return PoseFrame(
          timestampMs: ts,
          joints: {
            JointId.leftShoulder: shoulder,
            JointId.leftHip: hip,
            JointId.leftKnee: knee,
            JointId.leftAnkle: ankle,
          },
        );
      }

      // 1. Standing upright (180 deg)
      var snap = analyzer.processFrame(squatWithKneeAngle(180, 0));
      expect(snap.phase, RepPhase.ready);

      // 2. Shallow micro-bend (~134 deg -> < startThreshold 140, > partialBottom 128)
      for (int i = 1; i <= 6; i++) {
        snap = analyzer.processFrame(squatWithKneeAngle(134, i * 50));
      }
      expect(snap.primaryAngle, lessThan(140.0));
      expect(snap.primaryAngle, greaterThan(128.0));
      expect(snap.phase, RepPhase.eccentric);

      // 3. Stand back upright without completing rep -> MUST recover to ready (not stay stuck in eccentric)
      for (int i = 1; i <= 8; i++) {
        snap = analyzer.processFrame(squatWithKneeAngle(180, 400 + i * 50));
      }
      expect(snap.phase, RepPhase.ready);
      expect(snap.reps, 0);

      // 4. Mid-rep then >3s gap (walked out of camera frame) -> resets to ready cleanly
      final midFrame = SyntheticPoseGenerator.generate(profile: FormProfile.squat, elapsedSeconds: 1.0);
      for (int i = 0; i < 6; i++) {
        snap = analyzer.processFrame(PoseFrame(joints: midFrame.joints, timestampMs: 1000 + i * 50));
      }
      expect(snap.phase, isNot(RepPhase.ready));

      snap = analyzer.processFrame(squatWithKneeAngle(180, 6000));
      expect(snap.phase, RepPhase.ready);
    });

    test('parses natural hands-free Spanish voice commands and conversational questions accurately', () {
      expect(SpotterCommandParser.parse('pausa').type, SpotterCommandType.pause);
      expect(SpotterCommandParser.parse('Pausa el escáner').type, SpotterCommandType.pause);
      expect(SpotterCommandParser.parse('Sigue contando').type, SpotterCommandType.resume);
      expect(SpotterCommandParser.parse('Reinicia desde cero').type, SpotterCommandType.reset);
      expect(SpotterCommandParser.parse('Pon a cero').type, SpotterCommandType.reset);
      expect(SpotterCommandParser.parse('Silencio por favor').type, SpotterCommandType.muteCues);
      expect(SpotterCommandParser.parse('Activa el sonido').type, SpotterCommandType.unmuteCues);
      expect(SpotterCommandParser.parse('Terminar serie').type, SpotterCommandType.finish);
      expect(SpotterCommandParser.parse('Termina la serie').type, SpotterCommandType.finish);
      expect(SpotterCommandParser.parse('Guarda la serie').type, SpotterCommandType.finish);
      expect(SpotterCommandParser.parse('Cambia la cámara').type, SpotterCommandType.switchCamera);
      expect(SpotterCommandParser.parse('Cambia cámara').type, SpotterCommandType.switchCamera);
      expect(SpotterCommandParser.parse('Cambiar de cámara').type, SpotterCommandType.switchCamera);

      final switchIntent = SpotterCommandParser.parse('Cambia al peso muerto');
      expect(switchIntent.type, SpotterCommandType.switchProfile);
      expect(switchIntent.targetProfile, FormProfile.deadlift);

      final qIntent = SpotterCommandParser.parse('¿Estoy bajando suficiente en sentadilla?');
      expect(qIntent.type, SpotterCommandType.question);
    });

    test('OfflineSpotterBrain responds with live angles and flags pain safety with PAUSE', () {
      const snap = FormAnalysisSnapshot(
        reps: 5,
        formScore: 84,
        primaryAngle: 162,
        secondaryAngle: 26,
        minAngleReached: 109,
        phase: RepPhase.ready,
        cue: FormCue('ok', CueSeverity.good),
        spokenEvent: null,
        currentVelocity: 0.55,
        avgVelocity: 0.64,
        velocityLossPct: 16.0,
        estimatedRir: 3,
        barPath: [],
        jointStates: {},
        recentIssues: ['Baja un poco más para romper el paralelo'],
      );

      final depthRes = OfflineSpotterBrain.answer(
        question: '¿Estoy bajando suficiente?',
        exerciseName: 'Sentadilla con barra',
        profile: FormProfile.squat,
        snapshot: snap,
      );
      expect(depthRes.reply, contains('109'));
      expect(depthRes.suggestedAction, isNull);

      final painRes = OfflineSpotterBrain.answer(
        question: 'Me duele mucho la rodilla con un pinchazo',
        exerciseName: 'Sentadilla con barra',
        profile: FormProfile.squat,
        snapshot: snap,
      );
      expect(painRes.suggestedAction, 'PAUSE');
      expect(painRes.reply.toLowerCase(), contains('detén'));
    });

    test('packYuv420PlanesToNv21 accurately packs padded rowStride and semi-planar pixelStride=2 buffers', () {
      // 4x2 image with Y rowStride=6 (2 padding bytes/row) and semi-planar UV pixelStride=2, rowStride=4
      final yBytes = Uint8List.fromList([
        10, 11, 12, 13, 99, 99,
        20, 21, 22, 23, 99, 99,
      ]);
      // Semi-planar UV: pixelStride=2 -> valid U samples at indices 0, 2; V samples at indices 0, 2
      final uBytes = Uint8List.fromList([100, 0, 102, 0]);
      final vBytes = Uint8List.fromList([200, 0, 202, 0]);

      final nv21 = packYuv420PlanesToNv21(
        width: 4,
        height: 2,
        yBytes: yBytes,
        yRowStride: 6,
        yPixelStride: 1,
        uBytes: uBytes,
        uRowStride: 4,
        uPixelStride: 2,
        vBytes: vBytes,
        vRowStride: 4,
        vPixelStride: 2,
      );

      // Expected: 8 bytes Y (padding stripped) + 4 bytes interleaved VU (V0, U0, V1, U1) = 12 bytes
      expect(nv21.length, 12);
      expect(nv21.sublist(0, 8), [10, 11, 12, 13, 20, 21, 22, 23]);
      expect(nv21.sublist(8, 12), [200, 100, 202, 102]);
    });
  });

  group('B2B Club OS, Wellness & Spotter Voice Widget Screens (390x844 phone)', () {
    testWidgets('FormScannerScreen lets user ask Spotter via quick sheet and shows live reply card', (tester) async {
      await _pumpPhone(
        tester,
        const FormScannerScreen(
          args: FormScannerArgs(exerciseName: 'Sentadilla con barra', startInSimulator: true),
        ),
        [coachRepositoryProvider.overrideWithValue(_OfflineCoachRepo())],
      );
      await tester.pump(const Duration(seconds: 2));

      expect(find.text('Hablar'), findsOneWidget);
      await tester.tap(find.byTooltip('Preguntar por texto / chips'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Habla con tu Spotter IA'), findsOneWidget);
      await tester.tap(find.text('¿Cómo voy?'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.textContaining('Tú: "¿Cómo voy?"'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('ClubHubScreen renders commercial B2B showcase and ROI calculator without overflow', (tester) async {
      await _pumpPhone(
        tester,
        const ClubHubScreen(),
        [
          myOrganizationsProvider.overrideWith((ref) async => const []),
          orgDirectoryProvider.overrideWith((ref) async => const []),
        ],
      );

      expect(find.text('CarviGym Clubs & B2B'), findsOneWidget);
      expect(find.text('Crear mi Gimnasio o Empresa'), findsOneWidget);
      expect(find.text('Demo Club Pro'), findsOneWidget);
      await tester.drag(find.byType(ListView).first, const Offset(0, -500));
      await tester.pump();
      expect(find.textContaining('ROI'), findsWidgets);
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('ClubHubScreen renders active member club with QR pass, classes and leaderboard', (tester) async {
      final org = OrganizationSummary.fromJson({
        'id': 1,
        'name': 'Titan Arena Madrid',
        'slug': 'titan-arena',
        'orgType': 'GYM',
        'inviteCode': 'GYM-TITAN',
        'city': 'Madrid',
        'brandColor': '#7C5CFF',
        'subscriptionTier': 'PRO',
        'maxMembers': 500,
        'maxCapacity': 80,
        'monthlyFeeEur': 55.0,
        'memberCount': 42,
        'currentOccupancy': 18,
        'myRole': 'OWNER',
        'myMembershipStatus': 'ACTIVE',
        'myPlanName': 'Plan VIP Club',
        'myPassToken': 'PASS123456',
        'myQrPayload': 'CGPASS:GYM-TITAN:PASS123456',
      });
      final detail = OrganizationDetail(
        organization: org,
        occupancyPercent: 23,
        checkInsToday: 31,
        upcomingClasses: [
          GymClassItem(
            id: 10,
            title: 'Fuerza & Spotter IA',
            category: 'STRENGTH',
            coachName: 'Coach Carlos',
            room: 'Rack 1',
            startTime: DateTime.now().add(const Duration(hours: 2)),
            durationMinutes: 50,
            capacity: 14,
            confirmedCount: 9,
            waitlistCount: 0,
            myBookingStatus: null,
            full: false,
          ),
        ],
        announcements: [
          ClubAnnouncement(
            id: 1,
            title: 'Nuevo torneo de press banca',
            content: 'Inscríbete este sábado en recepción.',
            category: 'EVENT',
            pinned: true,
            authorName: 'Carlos',
            createdAt: DateTime.now(),
          ),
        ],
        leaderboard: [
          const ClubLeaderboardEntry(
            position: 1,
            userId: 1,
            username: 'carlos',
            displayName: 'Carlos',
            workouts30d: 14,
            checkIns30d: 16,
            volume30d: 45200,
            avgFormScore: 93,
            me: true,
          ),
        ],
      );

      await _pumpPhone(
        tester,
        const ClubHubScreen(),
        [
          myOrganizationsProvider.overrideWith((ref) async => [org]),
          organizationDetailProvider.overrideWith((ref, id) async => detail),
        ],
      );

      expect(find.text('Titan Arena Madrid'), findsWidgets);
      expect(find.text('Abrir Panel B2B Dirección & Coaches'), findsOneWidget);
      expect(find.text('Fichar entrada ahora (Check-in QR)'), findsOneWidget);
      await tester.drag(find.byType(ListView).first, const Offset(0, -600));
      await tester.pump();
      expect(find.text('Fuerza & Spotter IA'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('B2bDashboardScreen renders executive KPIs, churn radar and operations without overflow', (tester) async {
      final dash = B2bDashboard.fromJson({
        'organization': {
          'id': 1,
          'name': 'Titan Arena Madrid',
          'slug': 'titan-arena',
          'orgType': 'GYM',
          'inviteCode': 'GYM-TITAN',
          'brandColor': '#7C5CFF',
          'subscriptionTier': 'PRO',
          'maxMembers': 500,
          'maxCapacity': 80,
          'monthlyFeeEur': 55.0,
          'memberCount': 2,
          'currentOccupancy': 12,
          'myRole': 'OWNER',
        },
        'totalMembers': 2,
        'activeMembers': 1,
        'trialMembers': 0,
        'expiredMembers': 1,
        'estimatedMrrEur': 5500.0,
        'mrrAtRiskEur': 650.0,
        'saasPlanMonthlyEur': 249.0,
        'liveOccupancy': 12,
        'occupancyPercent': 15,
        'checkInsToday': 24,
        'checkInsLast7Days': 142,
        'retentionRatePct': 91.5,
        'activeParticipationPct': 78.0,
        'avgVerifiedFormScore': 91,
        'atRiskCount': 1,
        'members': [
          {
            'userId': 2,
            'username': 'luis',
            'displayName': 'Luis Pérez',
            'role': 'MEMBER',
            'membershipStatus': 'ACTIVE',
            'planName': 'Plan Ilimitado',
            'monthlyPriceEur': 55.0,
            'passToken': 'TOK999',
            'sessionsLast30Days': 0,
            'checkInsLast30Days': 0,
            'daysInactive': 16,
            'churnRiskScore': 72,
            'churnRiskLevel': 'HIGH',
            'churnReason': 'Inactivo hace 16 días · Alto riesgo de baja',
          },
        ],
        'atRiskMembers': [],
        'recentCheckIns': [],
        'departments': [],
        'peakHours': [
          {'hour': 7, 'label': '07:00', 'checkIns': 6},
          {'hour': 19, 'label': '19:00', 'checkIns': 18},
        ],
      });

      await _pumpPhone(
        tester,
        const B2bDashboardScreen(orgId: 1),
        [
          b2bDashboardProvider.overrideWith((ref, id) async => dash),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: dash.organization,
              occupancyPercent: 15,
              checkInsToday: 24,
              upcomingClasses: [
                GymClassItem(
                  id: 77,
                  title: 'HIIT Dirección',
                  category: 'HIIT',
                  coachName: 'Coach Ana',
                  room: 'Estudio 1',
                  startTime: DateTime.now().add(const Duration(hours: 3)),
                  durationMinutes: 45,
                  capacity: 15,
                  confirmedCount: 6,
                  waitlistCount: 0,
                  full: false,
                ),
              ],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
        ],
      );

      expect(find.text('5500 €'), findsOneWidget);
      expect(find.text('92%'), findsOneWidget);

      await tester.tap(find.text('Retención IA'));
      await tester.pumpAndSettle();
      expect(find.text('RADAR IA ANTI-ABANDONO'), findsOneWidget);
      expect(find.text('Luis Pérez (@luis)'), findsOneWidget);

      await tester.tap(find.text('QR & Clases'));
      await tester.pumpAndSettle();
      expect(find.text('Validar pase y registrar entrada'), findsOneWidget);
      await tester.drag(find.byType(ListView).first, const Offset(0, -500));
      await tester.pump();
      expect(find.text('HIIT Dirección'), findsOneWidget);

      await tester.tap(find.text('Licencia SaaS'));
      await tester.pumpAndSettle();
      expect(find.text('PLAN PRO'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('WellnessScreen renders readiness ring, macros, hydration and logged meals cleanly', (tester) async {
      final overview = WellnessOverview.fromJson({
        'today': {
          'date': '2026-12-04',
          'caloriesConsumed': 1420,
          'caloriesTarget': 2500,
          'proteinG': 112,
          'proteinTargetG': 160,
          'carbsG': 150,
          'carbsTargetG': 270,
          'fatG': 42,
          'fatTargetG': 70,
          'waterMl': 1750,
          'waterTargetMl': 2800,
          'sleepHours': 7.5,
          'energyLevel': 4,
          'stressLevel': 2,
          'bodyWeightKg': 78.2,
          'steps': 8400,
          'readinessScore': 84,
          'readinessLabel': 'Óptimo para rendir al máximo',
        },
        'meals': [
          {
            'id': 1,
            'logDate': '2026-12-04',
            'mealType': 'LUNCH',
            'name': 'Pollo con Arroz Basmati',
            'calories': 620,
            'proteinG': 50,
            'carbsG': 72,
            'fatG': 12,
          },
        ],
        'recentDays': [],
        'coachInsight': 'Te faltan 48 g de proteína para cerrar tu objetivo de hoy.',
      });

      await _pumpPhone(
        tester,
        const WellnessScreen(),
        [wellnessOverviewProvider.overrideWith((ref) async => overview)],
      );

      expect(find.text('Nutrición & Bienestar'), findsOneWidget);
      expect(find.text('84'), findsOneWidget);
      expect(find.text('1750 / 2800 ml'), findsOneWidget);
      await tester.drag(find.byType(ListView).first, const Offset(0, -650));
      await tester.pump();
      expect(find.text('Pollo con Arroz Basmati'), findsWidgets);
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });
  });
}
