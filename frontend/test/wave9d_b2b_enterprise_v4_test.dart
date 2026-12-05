import 'dart:async';
import 'dart:io';
import 'package:carvigym/config/theme.dart';
import 'package:carvigym/models/body_measurement.dart';
import 'package:carvigym/models/coaching.dart';
import 'package:carvigym/models/organization.dart';
import 'package:carvigym/models/program.dart';
import 'package:carvigym/models/recovery.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/providers/coaching_provider.dart';
import 'package:carvigym/providers/organization_provider.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/coaching_repository.dart';
import 'package:carvigym/repositories/organization_repository.dart';
import 'package:carvigym/screens/club/b2b_dashboard_screen.dart';
import 'package:carvigym/screens/club/client_dossier_screen.dart';
import 'package:carvigym/screens/club/club_hub_screen.dart';
import 'package:carvigym/screens/club/gym_wallboard_screen.dart';
import 'package:carvigym/screens/club/reception_kiosk_screen.dart';
import 'package:carvigym/services/report_exporter.dart';
import 'package:carvigym/services/screen_security_service.dart';
import 'package:carvigym/services/websocket_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:stomp_dart_client/stomp_dart_client.dart';

// ------------------------------------------------------------------ Helpers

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

Future<void> _pumpApp(
  WidgetTester tester,
  Widget child, {
  required List<Override> overrides,
  Size logicalSize = const Size(1280, 900),
  bool disableAnimations = true,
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
          data: MediaQuery.of(context).copyWith(disableAnimations: disableAnimations),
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

Future<void> _ensureAndTap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump(const Duration(milliseconds: 150));
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 350));
}

// ------------------------------------------------------------------ Captive Portal Dio Adapter

class _HtmlCaptivePortalAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      '<!DOCTYPE html><html><head><title>Hotel Wi-Fi Login</title></head><body>Sign in</body></html>',
      200,
      headers: {
        Headers.contentTypeHeader: ['text/html; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _StaticBodyAdapter implements HttpClientAdapter {
  final String body;

  _StaticBodyAdapter(this.body);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['text/plain; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

// ------------------------------------------------------------------ Fake WebSocket Service

class _WsHarness {
  _RecordingWebSocketService? service;

  WebSocketService attach(Ref ref) {
    service = _RecordingWebSocketService(ref);
    ref.onDispose(service!.dispose);
    return service!;
  }

  List<String> get subscribedDestinations => service?.subscribedDestinations ?? const [];
  void setState(WebSocketConnectionState next) => service?.pushState(next);
  void emit(String destination, String body) => service?.emitFrame(destination, body);
}

class _RecordingWebSocketService extends WebSocketService {
  final List<String> subscribedDestinations = [];
  final Map<String, List<TopicMessageCallback>> _callbacks = {};
  final StreamController<WebSocketConnectionState> _fakeState =
      StreamController<WebSocketConnectionState>.broadcast();
  final StreamController<void> _fakeReconnect = StreamController<void>.broadcast();
  WebSocketConnectionState _current = WebSocketConnectionState.connected;

  _RecordingWebSocketService(super.ref) : super(isTestEnv: true);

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
    subscribedDestinations.add(destination);
    _callbacks.putIfAbsent(destination, () => []).add(callback);
    return () => _callbacks[destination]?.remove(callback);
  }

  void pushState(WebSocketConnectionState next) {
    _current = next;
    if (!_fakeState.isClosed) _fakeState.add(next);
  }

  void emitFrame(String destination, String body) {
    final frame = StompFrame(command: 'MESSAGE', headers: {'destination': destination}, body: body);
    for (final cb in List<TopicMessageCallback>.from(_callbacks[destination] ?? const [])) {
      cb(frame);
    }
  }

  @override
  void dispose() {
    _fakeState.close();
    _fakeReconnect.close();
    super.dispose();
  }
}

// ------------------------------------------------------------------ Fake Repositories

class _FakeV4OrgRepo extends OrganizationRepository {
  _FakeV4OrgRepo() : super(Dio());

  // Waiver tracking
  int acceptWaiverCalls = 0;
  String? lastWaiverSignedName;
  Map<String, bool>? lastParqAnswers;
  String? lastIceName;
  String? lastIcePhone;
  int updateWaiverTemplateCalls = 0;
  String? lastWaiverTitle;
  int updateClearanceCalls = 0;
  int? lastClearedUserId;
  String? lastClearanceStatus;

  // Announcement tracking
  int markReadCalls = 0;
  int? lastMarkedReadAnnId;
  int createAnnCalls = 0;
  int updateAnnCalls = 0;
  int deleteAnnCalls = 0;
  bool? lastUpdatedAnnPinned;
  bool? lastUpdatedAnnClearExpiresAt;
  String? lastUpdatedAnnDept;

  // RGPD & member updates
  bool? lastShareWellnessAggregate;
  bool? lastShareWellnessWithCoach;
  int updateMemberCalls = 0;
  int? lastUpdatedMemberUserId;
  String? lastUpdatedMemberStatus;

  // Subscription & White-Label
  int updateSubCalls = 0;
  String? lastSubTier;
  String? lastSubBillingCycle;
  String? lastSubBillingEmail;
  String? lastSubDefaultDepts;
  int? lastSubLateCancelHours;
  bool? lastSubPublicDirectory;
  bool? lastSubAllowSelfCheckIn;
  bool? lastSubRequireWaiver;

  // Retention
  int sendOfferCalls = 0;
  int? lastOfferUserId;
  String? lastOfferType;
  int batchOutreachCalls = 0;
  List<int>? lastBatchUserIds;
  int upsertPlaybookCalls = 0;
  String? lastPlaybookTrigger;
  String? lastPlaybookName;
  int? lastPlaybookDays;
  String? lastPlaybookChannel;
  String? lastPlaybookMsg;
  bool? lastPlaybookActive;
  int redeemOfferCalls = 0;
  String? lastRedeemedCode;

  // PT Packs
  int createPtPackCalls = 0;
  int? lastPtPackUserId;
  String? lastPtPackName;
  int consumePtPackCalls = 0;
  int? lastConsumedPackId;
  int adjustPtPackCalls = 0;
  int? lastAdjustedDelta;

  // Check-in, Waiver Fetch & Audit Export
  Future<WaiverTemplate> Function(int orgId)? onGetCurrentWaiver;
  CheckInResult? nextCheckInResult;
  CheckInResult? nextOverrideCheckInResult;
  int checkInOverrideCalls = 0;
  String? lastOverridePassCode;
  int? lastOverrideMemberUserId;
  String? lastOverrideMethod;
  int exportAuditCalls = 0;
  String? lastExportAuditFormat;

  @override
  Future<WaiverTemplate> getCurrentWaiver(int orgId) async {
    if (onGetCurrentWaiver != null) return onGetCurrentWaiver!(orgId);
    return _sampleWaiverTemplate();
  }

  @override
  Future<WaiverAcceptance> acceptWaiver(
    int orgId, {
    required String signedFullName,
    Map<String, bool>? parqAnswers,
    String? emergencyContactName,
    String? emergencyContactPhone,
    String? emergencyContactRelation,
  }) async {
    acceptWaiverCalls++;
    lastWaiverSignedName = signedFullName;
    lastParqAnswers = parqAnswers;
    lastIceName = emergencyContactName;
    lastIcePhone = emergencyContactPhone;
    final hasYes = (parqAnswers ?? const {}).values.any((v) => v);
    return WaiverAcceptance.fromJson({
      'id': 501,
      'templateId': 10,
      'templateVersion': 2,
      'userId': 1,
      'signedFullName': signedFullName,
      'parqAnswers': parqAnswers ?? const {},
      'parqFlagged': hasYes,
      'clearanceStatus': hasYes ? 'MEDICAL_REVIEW_REQUIRED' : 'CLEARED',
      'emergencyContactName': emergencyContactName,
      'emergencyContactPhone': emergencyContactPhone,
      'emergencyContactRelation': emergencyContactRelation,
      'acceptedAt': DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<WaiverTemplate> updateWaiverTemplate(
    int orgId, {
    required String title,
    required String legalBody,
    bool requireParq = true,
    bool requireEmergencyContact = true,
    bool? requireWaiverForAccess,
  }) async {
    updateWaiverTemplateCalls++;
    lastWaiverTitle = title;
    return WaiverTemplate.fromJson({
      'id': 11,
      'organizationId': orgId,
      'title': title,
      'versionNumber': 3,
      'legalBody': legalBody,
      'requireParq': requireParq,
      'requireEmergencyContact': requireEmergencyContact,
      'requireWaiverForAccess': requireWaiverForAccess ?? true,
      'parqQuestions': const [],
      'mySignedCurrentVersion': true,
    });
  }

  @override
  Future<MemberWaiverStatus> updateMemberClearance(
    int orgId,
    int userId, {
    required String clearanceStatus,
    String? note,
  }) async {
    updateClearanceCalls++;
    lastClearedUserId = userId;
    lastClearanceStatus = clearanceStatus;
    return MemberWaiverStatus.fromJson({
      'userId': userId,
      'username': 'sofia',
      'displayName': 'Sofía Ruiz',
      'signedCurrentVersion': true,
      'signedVersionNumber': 2,
      'parqFlagged': true,
      'clearanceStatus': clearanceStatus,
      'clearanceNote': note,
    });
  }

  @override
  Future<ClubAnnouncement> markAnnouncementRead(int orgId, int announcementId) async {
    markReadCalls++;
    lastMarkedReadAnnId = announcementId;
    return ClubAnnouncement.fromJson({
      'id': announcementId,
      'title': 'Aviso leído',
      'content': 'Contenido confirmado',
      'category': 'URGENT',
      'priority': 'URGENT',
      'pinned': true,
      'readByMe': true,
      'readCount': 15,
      'readRatePct': 75.0,
    });
  }

  @override
  Future<ClubAnnouncement> createAnnouncement(
    int orgId, {
    required String title,
    required String content,
    String category = 'GENERAL',
    bool pinned = false,
    String? audienceScope,
    String? targetDepartment,
    int? targetCoachUserId,
    String? priority,
    DateTime? expiresAt,
  }) async {
    createAnnCalls++;
    return ClubAnnouncement.fromJson({
      'id': 99,
      'title': title,
      'content': content,
      'category': category,
      'priority': priority ?? 'NORMAL',
      'audienceScope': audienceScope ?? 'ALL',
      'pinned': pinned,
    });
  }

  @override
  Future<ClubAnnouncement> updateAnnouncement(
    int orgId,
    int announcementId, {
    String? title,
    String? content,
    String? category,
    bool? pinned,
    String? audienceScope,
    String? targetDepartment,
    int? targetCoachUserId,
    String? priority,
    DateTime? expiresAt,
    bool? clearExpiresAt,
  }) async {
    updateAnnCalls++;
    lastUpdatedAnnPinned = pinned;
    lastUpdatedAnnClearExpiresAt = clearExpiresAt;
    lastUpdatedAnnDept = targetDepartment;
    return ClubAnnouncement.fromJson({
      'id': announcementId,
      'title': title ?? 'Editado',
      'content': content ?? 'Contenido',
      'category': category ?? 'GENERAL',
      'pinned': pinned ?? false,
    });
  }

  @override
  Future<void> deleteAnnouncement(int orgId, int announcementId) async {
    deleteAnnCalls++;
  }

  @override
  Future<OrganizationMemberItem> updateMyMembership(
    int orgId, {
    String? department,
    bool? shareWellnessAggregate,
    bool? shareWellnessWithCoach,
  }) async {
    if (shareWellnessAggregate != null) lastShareWellnessAggregate = shareWellnessAggregate;
    if (shareWellnessWithCoach != null) lastShareWellnessWithCoach = shareWellnessWithCoach;
    return OrganizationMemberItem.fromJson({
      'userId': 1,
      'username': 'miembro',
      'displayName': 'Miembro Demo',
      'role': 'MEMBER',
      'membershipStatus': 'ACTIVE',
      'shareWellnessAggregate': shareWellnessAggregate ?? true,
      'shareWellnessWithCoach': shareWellnessWithCoach ?? false,
    });
  }

  @override
  Future<OrganizationMemberItem> updateMember(
    int orgId,
    int memberUserId, {
    String? role,
    String? membershipStatus,
    String? planName,
    double? monthlyPriceEur,
    String? department,
    String? renewalDate,
  }) async {
    updateMemberCalls++;
    lastUpdatedMemberUserId = memberUserId;
    lastUpdatedMemberStatus = membershipStatus;
    return OrganizationMemberItem.fromJson({
      'userId': memberUserId,
      'username': 'pending_user',
      'displayName': 'Lucía Pendiente',
      'role': role ?? 'MEMBER',
      'membershipStatus': membershipStatus ?? 'ACTIVE',
      'planName': planName ?? 'Mensual',
      'monthlyPriceEur': monthlyPriceEur ?? 49.0,
    });
  }

  @override
  Future<OrganizationSummary> updateSubscription(
    int orgId, {
    String? subscriptionTier,
    String? billingCycle,
    String? billingEmail,
    String? tagline,
    String? brandColor,
    String? secondaryColor,
    int? maxCapacity,
    double? monthlyFeeEur,
    String? description,
    String? defaultDepartments,
    bool? isPublicDirectory,
    bool? requireJoinApproval,
    bool? allowSelfCheckIn,
    int? lateCancelHours,
    bool? requireWaiverForAccess,
  }) async {
    updateSubCalls++;
    lastSubTier = subscriptionTier;
    lastSubBillingCycle = billingCycle;
    lastSubBillingEmail = billingEmail;
    lastSubDefaultDepts = defaultDepartments;
    lastSubLateCancelHours = lateCancelHours;
    lastSubPublicDirectory = isPublicDirectory;
    lastSubAllowSelfCheckIn = allowSelfCheckIn;
    lastSubRequireWaiver = requireWaiverForAccess;
    return _sampleOrg(
      id: orgId,
      subscriptionTier: subscriptionTier ?? 'PRO',
      billingCycle: billingCycle ?? 'MONTHLY',
    );
  }

  @override
  Future<RetentionIntervention> sendRetentionOffer(
    int orgId,
    int userId, {
    String offerType = 'FREE_PT_SESSION',
    String? offerLabel,
    required String message,
    int validDays = 14,
  }) async {
    sendOfferCalls++;
    lastOfferUserId = userId;
    lastOfferType = offerType;
    return RetentionIntervention.fromJson({
      'id': 88,
      'userId': userId,
      'memberName': 'Carlos Riesgo',
      'offerType': offerType,
      'offerCode': 'WIN-9988X',
      'offerLabel': offerLabel ?? '20% DTO 2 meses',
      'status': 'SENT',
      'createdAt': DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<BatchOutreachResult> sendBatchOutreach(
    int orgId, {
    List<int>? userIds,
    String offerType = 'FREE_PT_SESSION',
    String? offerLabel,
    required String message,
    int validDays = 14,
  }) async {
    batchOutreachCalls++;
    lastBatchUserIds = userIds;
    return BatchOutreachResult.fromJson({
      'sentCount': 3,
      'skippedCooldownCount': 1,
      'skippedIneligibleCount': 0,
      'interventions': const [],
    });
  }

  @override
  Future<RetentionPlaybook> upsertRetentionPlaybook(
    int orgId,
    String triggerType, {
    required String name,
    int inactivityDays = 14,
    String channel = 'CHAT_NUDGE',
    required String messageTemplate,
    bool active = true,
  }) async {
    upsertPlaybookCalls++;
    lastPlaybookTrigger = triggerType;
    lastPlaybookName = name;
    lastPlaybookDays = inactivityDays;
    lastPlaybookChannel = channel;
    lastPlaybookMsg = messageTemplate;
    lastPlaybookActive = active;
    return RetentionPlaybook.fromJson({
      'id': 1,
      'triggerType': triggerType,
      'name': name,
      'inactivityDays': inactivityDays,
      'channel': channel,
      'messageTemplate': messageTemplate,
      'active': active,
    });
  }

  @override
  Future<RetentionIntervention> redeemRetentionOffer(int orgId, String offerCode) async {
    redeemOfferCalls++;
    lastRedeemedCode = offerCode;
    return RetentionIntervention.fromJson({
      'id': 91,
      'userId': 31,
      'memberName': 'Carlos Riesgo',
      'offerType': 'DISCOUNT_20',
      'offerCode': offerCode.toUpperCase(),
      'offerLabel': '20% descuento',
      'status': 'REDEEMED',
      'createdAt': DateTime.now().toIso8601String(),
      'redeemedAt': DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<PtSessionPack> createPtPack(
    int orgId, {
    required int userId,
    int? coachUserId,
    required String packName,
    required int totalCredits,
    required double priceEur,
    String? expiresAt,
    String? notes,
  }) async {
    createPtPackCalls++;
    lastPtPackUserId = userId;
    lastPtPackName = packName;
    return PtSessionPack.fromJson({
      'id': 402,
      'organizationId': orgId,
      'userId': userId,
      'memberName': 'Sofía Ruiz',
      'packName': packName,
      'totalCredits': totalCredits,
      'remainingCredits': totalCredits,
      'priceEur': priceEur,
      'status': 'ACTIVE',
      'purchasedAt': DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<PtSessionPack> consumePtCredits(
    int orgId,
    int packId, {
    int credits = 1,
    String? reason,
  }) async {
    consumePtPackCalls++;
    lastConsumedPackId = packId;
    return PtSessionPack.fromJson({
      'id': packId,
      'organizationId': orgId,
      'userId': 31,
      'memberName': 'Sofía Ruiz',
      'packName': 'Bono 10 PT',
      'totalCredits': 10,
      'remainingCredits': 1,
      'priceEur': 350.0,
      'status': 'ACTIVE',
      'purchasedAt': DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<PtSessionPack> adjustPtCredits(
    int orgId,
    int packId, {
    required int deltaCredits,
    required String reason,
  }) async {
    adjustPtPackCalls++;
    lastAdjustedDelta = deltaCredits;
    return PtSessionPack.fromJson({
      'id': packId,
      'organizationId': orgId,
      'userId': 31,
      'memberName': 'Sofía Ruiz',
      'packName': 'Bono 10 PT',
      'totalCredits': 10,
      'remainingCredits': 4,
      'priceEur': 350.0,
      'status': 'ACTIVE',
      'purchasedAt': DateTime.now().toIso8601String(),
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
        CheckInResult.fromJson({
          'accessGranted': true,
          'action': 'CHECK_IN',
          'memberUserId': memberUserId ?? 31,
          'memberName': 'Sofía Ruiz',
          'currentOccupancy': 24,
          'maxCapacity': 80,
          'occupancyPercent': 30,
          'message': 'Acceso concedido',
        });
  }

  @override
  Future<CheckInResult> checkInWithWaiverOverride(
    int orgId, {
    String? passCode,
    int? memberUserId,
    String? method,
    bool overrideWaiver = true,
  }) async {
    checkInOverrideCalls++;
    lastOverridePassCode = passCode;
    lastOverrideMemberUserId = memberUserId;
    lastOverrideMethod = method;
    return nextOverrideCheckInResult ??
        CheckInResult.fromJson({
          'accessGranted': true,
          'action': 'CHECK_IN',
          'memberUserId': memberUserId ?? 31,
          'memberName': 'Sofía Ruiz',
          'currentOccupancy': 25,
          'maxCapacity': 80,
          'occupancyPercent': 31,
          'message': 'Entrada autorizada con override auditado',
        });
  }

  @override
  Future<String> exportAuditLogs(
    int orgId, {
    String format = 'csv',
    String? action,
    int? days,
  }) async {
    exportAuditCalls++;
    lastExportAuditFormat = format;
    return format == 'json'
        ? '[{"id":1,"action":"KIOSK_WAIVER_OVERRIDDEN"}]'
        : 'id,action,actor\n1,KIOSK_WAIVER_OVERRIDDEN,Ana Admin\n';
  }
}

class _FakeV4CoachingRepo extends CoachingRepository {
  _FakeV4CoachingRepo() : super(Dio());

  int updateGoalsCalls = 0;
  Set<String>? lastClearFields;
  int? lastTargetCalories;
  double? lastTargetWeightKg;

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
    updateGoalsCalls++;
    lastClearFields = clearFields;
    lastTargetCalories = targetCalories;
    lastTargetWeightKg = targetWeightKg;
    return _sampleDossier(wellnessConsentGranted: true);
  }
}

// ------------------------------------------------------------------ Fixtures

OrganizationSummary _sampleOrg({
  int id = 2,
  String name = 'Iron Forge Madrid',
  String orgType = 'GYM',
  String myRole = 'OWNER',
  String myMembershipStatus = 'ACTIVE',
  String subscriptionTier = 'PRO',
  String billingCycle = 'MONTHLY',
  bool requireWaiverForAccess = true,
  String? myParqClearanceStatus,
  int myPtCreditsRemaining = 6,
  bool myShareWellnessAggregate = true,
  bool myShareWellnessWithCoach = false,
}) =>
    OrganizationSummary.fromJson({
      'id': id,
      'name': name,
      'slug': 'iron-forge-madrid',
      'orgType': orgType,
      'tagline': 'Fuerza y Rendimiento',
      'city': 'Madrid',
      'brandColor': '#F97316',
      'secondaryColor': '#06B6D4',
      'inviteCode': 'IRON-2026',
      'maxCapacity': 80,
      'currentOccupancy': 24,
      'memberCount': 142,
      'monthlyFeeEur': 59.0,
      'subscriptionTier': subscriptionTier,
      'billingCycle': billingCycle,
      'billingEmail': 'billing@ironforge.es',
      'defaultDepartments': 'General, Ventas',
      'isPublicDirectory': true,
      'allowSelfCheckIn': true,
      'lateCancelHours': 4,
      'requireWaiverForAccess': requireWaiverForAccess,
      'myRole': myRole,
      'myMembershipStatus': myMembershipStatus,
      'myPassToken': 'CGPASS:2:1:DEMO',
      'myParqClearanceStatus': myParqClearanceStatus,
      'myPtCreditsRemaining': myPtCreditsRemaining,
      'myShareWellnessAggregate': myShareWellnessAggregate,
      'myShareWellnessWithCoach': myShareWellnessWithCoach,
    });

WaiverTemplate _sampleWaiverTemplate({bool signed = false}) => WaiverTemplate.fromJson({
      'id': 10,
      'organizationId': 2,
      'title': 'Exención de Responsabilidad y PAR-Q+ v2',
      'versionNumber': 2,
      'legalBody': 'Declaro estar en condiciones físicas adecuadas para entrenar.',
      'requireParq': true,
      'requireEmergencyContact': true,
      'requireWaiverForAccess': true,
      'mySignedCurrentVersion': signed,
      'parqQuestions': [
        {'id': 'q1', 'text': '¿Le ha dicho su médico alguna vez que padece un problema cardíaco?'},
        {'id': 'q2', 'text': '¿Siente dolor en el pecho al realizar actividad física?'},
      ],
    });

MyPtPacks _sampleMyPtPacks() => MyPtPacks.fromJson({
      'totalRemainingCredits': 6,
      'packs': [
        {
          'id': 401,
          'organizationId': 2,
          'userId': 1,
          'memberName': 'Miembro Demo',
          'coachName': 'Coach Marta',
          'packName': 'Bono 10 Sesiones PT',
          'totalCredits': 10,
          'remainingCredits': 6,
          'priceEur': 350.0,
          'status': 'ACTIVE',
          'purchasedAt': DateTime.now().subtract(const Duration(days: 15)).toIso8601String(),
        }
      ],
      'recentTransactions': [
        {
          'id': 701,
          'packId': 401,
          'packName': 'Bono 10 Sesiones PT',
          'deltaCredits': -1,
          'balanceAfter': 6,
          'transactionType': 'CONSUME',
          'reason': 'Sesión fuerza tren inferior',
          'actorName': 'Coach Marta',
          'createdAt': DateTime.now().subtract(const Duration(days: 2)).toIso8601String(),
        }
      ],
    });

List<ClubAnnouncement> _sampleStaffAnnouncements() => [
      ClubAnnouncement.fromJson({
        'id': 10,
        'title': 'Horario Puente Diciembre',
        'content': 'Abrimos de 08:00 a 15:00 los festivos.',
        'category': 'SCHEDULE',
        'priority': 'IMPORTANT',
        'audienceScope': 'ALL',
        'pinned': false,
        'readCount': 84,
        'readRatePct': 70.0,
        'readByMe': false,
      }),
    ];

B2bDashboard _sampleB2bDashboard({
  OrganizationSummary? org,
  List<OrganizationMemberItem>? members,
}) {
  final effectiveOrg = org ?? _sampleOrg();
  final effectiveMembers = members ??
      [
        OrganizationMemberItem.fromJson({
          'userId': 31,
          'username': 'carlos_risk',
          'displayName': 'Carlos Riesgo',
          'role': 'MEMBER',
          'membershipStatus': 'ACTIVE',
          'planName': 'Ilimitado',
          'monthlyPriceEur': 59.0,
          'churnRiskLevel': 'HIGH',
          'churnRiskScore': 88,
          'daysInactive': 16,
          'currentlyInside': true,
          'passToken': 'CGPASS:2:31:CARLOS',
          'parqClearanceStatus': 'MEDICAL_REVIEW_REQUIRED',
        }),
        OrganizationMemberItem.fromJson({
          'userId': 32,
          'username': 'lucia_pending',
          'displayName': 'Lucía Pendiente',
          'role': 'MEMBER',
          'membershipStatus': 'PENDING',
          'planName': 'Estándar',
          'monthlyPriceEur': 49.0,
          'churnRiskLevel': 'LOW',
          'churnRiskScore': 10,
          'currentlyInside': false,
          'passToken': 'CGPASS:2:32:LUCIA',
        }),
      ];
  return B2bDashboard(
    organization: effectiveOrg,
    totalMembers: 126,
    activeMembers: 120,
    trialMembers: 4,
    expiredMembers: 2,
    estimatedMrrEur: 7080.0,
    mrrAtRiskEur: 295.0,
    recoverableExpiredMrrEur: 118.0,
    saasPlanMonthlyEur: 249.0,
    liveOccupancy: 24,
    occupancyPercent: 30,
    checkInsToday: 38,
    checkInsLast7Days: 245,
    retentionRatePct: 92.5,
    activeParticipationPct: 74.0,
    atRiskCount: 3,
    members: effectiveMembers,
    atRiskMembers: effectiveMembers.where((m) => m.churnRiskLevel == 'HIGH').toList(),
    recentCheckIns: const [],
    departments: const [],
    peakHours: const [
      PeakHourStat(hour: 18, label: '18:00', checkIns: 22),
      PeakHourStat(hour: 19, label: '19:00', checkIns: 28),
    ],
  );
}

RetentionSummary _sampleRetentionSummary() => RetentionSummary.fromJson({
      'recoveredMrr30dEur': 413.0,
      'membersRescued30d': 7,
      'totalInterventions30d': 18,
      'openInterventions': 4,
      'rescueConversionPct': 38.9,
      'playbooks': [
        {
          'id': 1,
          'triggerType': 'INACTIVE_14D',
          'name': 'Rescate 14 días inactivo',
          'inactivityDays': 14,
          'channel': 'CHAT_NUDGE',
          'messageTemplate': '¡Te echamos de menos! Vuelve esta semana.',
          'active': true,
        },
      ],
      'recentInterventions': const [],
    });

WaiverCompliance _sampleWaiverCompliance() => WaiverCompliance.fromJson({
      'organizationId': 2,
      'currentVersionNumber': 2,
      'signedCurrentCount': 110,
      'pendingSignatureCount': 8,
      'medicalReviewCount': 1,
      'clearedCount': 109,
      'compliancePct': 91.7,
      'members': [
        {
          'userId': 31,
          'username': 'carlos_risk',
          'displayName': 'Carlos Riesgo',
          'signedCurrentVersion': true,
          'signedVersionNumber': 2,
          'parqFlagged': true,
          'clearanceStatus': 'MEDICAL_REVIEW_REQUIRED',
          'emergencyContactName': 'Elena Riesgo',
          'emergencyContactPhone': '+34 600 111 222',
        },
      ],
    });

AuditLogPage _sampleAuditPage({
  int page = 0,
  int totalPages = 1,
  int totalElements = 1,
}) =>
    AuditLogPage.fromJson({
      'page': page,
      'size': 25,
      'totalElements': totalElements,
      'totalPages': totalPages,
      'items': [
        {
          'id': 901,
          'organizationId': 2,
          'actorUserId': 1,
          'actorName': 'Ana Owner',
          'action': 'KIOSK_WAIVER_OVERRIDDEN',
          'targetType': 'MEMBER',
          'targetId': 31,
          'summary': 'Override de waiver autorizado para Carlos Riesgo',
          'metadataJson': '{"method":"KIOSK","override":true}',
          'createdAt': DateTime.now().subtract(const Duration(minutes: 15)).toIso8601String(),
        },
      ],
    });

PtRevenueForecast _samplePtForecast() => PtRevenueForecast.fromJson({
      'deferredRevenueEur': 1400.0,
      'recognizedRevenue30dEur': 875.0,
      'sessionsConsumed30d': 25,
      'totalRemainingCredits': 40,
      'lowBalanceUpsellCandidates': [
        {
          'packId': 401,
          'userId': 31,
          'memberName': 'Carlos Riesgo',
          'packName': 'Bono 10 PT',
          'remainingCredits': 2,
          'totalCredits': 10,
        },
      ],
    });

List<PtSessionPack> _samplePtPacks() => [
      PtSessionPack.fromJson({
        'id': 401,
        'organizationId': 2,
        'userId': 31,
        'memberName': 'Carlos Riesgo',
        'coachName': 'Coach Marta',
        'packName': 'Bono 10 PT',
        'totalCredits': 10,
        'remainingCredits': 2,
        'priceEur': 350.0,
        'status': 'ACTIVE',
        'purchasedAt': DateTime.now().subtract(const Duration(days: 20)).toIso8601String(),
      }),
    ];

ClientDossier _sampleDossier({required bool wellnessConsentGranted}) => ClientDossier(
      organizationId: 2,
      userId: 31,
      username: 'carlos_risk',
      displayName: 'Carlos Riesgo',
      membershipStatus: 'ACTIVE',
      targetWorkoutsPerWeek: 4,
      targetWeightKg: 80.5,
      targetCalories: 2450,
      targetProteinG: 175,
      bodyGoalSummary: 'Recomposición corporal',
      goalTargetDate: '2027-03-01',
      wellnessConsentGranted: wellnessConsentGranted,
      currentStreak: 3,
      recovery: Recovery.fromJson({
        'overall': 78,
        'muscles': const [],
        'biomechanics': {
          'balanceScore': 86,
          'pushPullRatio': 1.05,
          'upperLowerRatio': 1.1,
          'setsLast7Days': 42,
          'deloadRecommended': false,
          'deloadShieldActive': false,
          'alerts': const [],
        },
      }),
      bodyMeasurements: wellnessConsentGranted
          ? BodyMeasurementOverview.fromJson({
              'latest': {
                'id': 1,
                'measuredOn': '2026-12-01',
                'weightKg': 82.4,
                'bodyFatPct': 16.5,
                'waistCm': 84.0,
                'chestCm': 104.0,
              },
              'history': const [],
            })
          : null,
      waiverStatus: 'MEDICAL_REVIEW_REQUIRED',
      parqRiskFlagged: true,
      emergencyContactName: 'Elena Riesgo',
      emergencyContactPhone: '+34 600 111 222',
      emergencyContactRelation: 'Hermana',
      ptCreditsRemaining: 2,
      activePtPacks: _samplePtPacks(),
      activeProgram: TrainingProgram.fromJson({
        'id': 77,
        'name': 'Hipertrofia V10 Élite',
        'goal': 'HYPERTROPHY',
        'durationWeeks': 6,
        'daysPerWeek': 4,
        'currentWeek': 3,
        'status': 'ACTIVE',
        'completedDays': 10,
        'totalDays': 24,
        'adherencePct': 83.0,
      }),
      checkInAnalytics: MemberCheckInAnalytics.fromJson({
        'userId': 31,
        'totalCheckIns90d': 34,
        'avgWeeklyCheckIns': 2.8,
        'avgSessionDurationMinutes': 64,
        'preferredTimeSlot': 'Tarde (18:00-21:00)',
        'classAttendanceRatePct': 85.0,
        'weeklyTrend8w': [
          {'weekStart': '2026-11-16', 'checkIns': 3},
          {'weekStart': '2026-11-23', 'checkIns': 4},
        ],
        'recentTimeline': [
          {
            'id': 501,
            'checkedInAt': DateTime.now().subtract(const Duration(days: 1)).toIso8601String(),
            'method': 'KIOSK',
            'durationMinutes': 68,
          },
        ],
      }),
    );

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting('es', null);
    await _loadFonts();
  });

  // =========================================================================
  // GROUP 1: Transport Security, Captive-Portal HTML Guard & Zero-Completer
  // =========================================================================
  group('1. Captive-Portal Guard, Zero-Completer Providers & Model Contracts', () {
    test('Captive-portal HTML 200 OK is rejected across Organization & Coaching repositories',
        () async {
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost:8080/api'));
      dio.httpClientAdapter = _HtmlCaptivePortalAdapter();
      final orgRepo = OrganizationRepository(dio);
      final coachingRepo = CoachingRepository(dio);

      final calls = <Future<dynamic> Function()>[
        () => orgRepo.getCurrentWaiver(2),
        () => orgRepo.getWaiverCompliance(2),
        () => orgRepo.listPtPacks(2),
        () => orgRepo.getPtRevenueForecast(2),
        () => orgRepo.getRetentionSummary(2),
        () => orgRepo.listAuditLogs(2),
        () => orgRepo.exportAuditLogs(2, format: 'csv'),
        () => coachingRepo.getClientDossier(2, 31),
      ];

      for (final fn in calls) {
        await expectLater(
          fn(),
          throwsA(
            isA<DioException>().having(
              (e) => e.message,
              'message',
              contains(captivePortalErrorMessage),
            ),
          ),
        );
      }
    });

    test('Unauthenticated providers resolve immediately with [] or UnauthenticatedException (no Completer hang)',
        () async {
      final container = ProviderContainer(
        overrides: [
          currentUserIdProvider.overrideWithValue(null),
        ],
      );
      addTearDown(container.dispose);

      // List providers cleanly resolve to empty lists
      expect(
        await container.read(orgAnnouncementsProvider(2).future).timeout(const Duration(seconds: 1)),
        isEmpty,
      );
      expect(
        await container
            .read(ptPacksProvider((orgId: 2, userId: null)).future)
            .timeout(const Duration(seconds: 1)),
        isEmpty,
      );
      expect(
        await container
            .read(retentionPlaybooksProvider(2).future)
            .timeout(const Duration(seconds: 1)),
        isEmpty,
      );
      expect(
        await container
            .read(coachingNotesProvider((orgId: 2, clientUserId: 31)).future)
            .timeout(const Duration(seconds: 1)),
        isEmpty,
      );

      // Single-object providers fail fast with UnauthenticatedException
      await expectLater(
        container.read(currentWaiverProvider(2).future).timeout(const Duration(seconds: 1)),
        throwsA(isA<UnauthenticatedException>()),
      );
      await expectLater(
        container.read(retentionSummaryProvider(2).future).timeout(const Duration(seconds: 1)),
        throwsA(isA<UnauthenticatedException>()),
      );
      await expectLater(
        container
            .read(auditLogPageProvider(
              (orgId: 2, action: null, actorUserId: null, days: null, page: 0, size: 25),
            ).future)
            .timeout(const Duration(seconds: 1)),
        throwsA(isA<UnauthenticatedException>()),
      );
      await expectLater(
        container
            .read(clientDossierProvider((orgId: 2, clientUserId: 31)).future)
            .timeout(const Duration(seconds: 1)),
        throwsA(isA<UnauthenticatedException>()),
      );
    });

    test('CheckInResult.isWaiverBlocked & OrganizationSummary.isKioskStaff edge cases', () {
      final waiverBlocked = CheckInResult.fromJson({
        'accessGranted': false,
        'action': 'WAIVER_REQUIRED',
        'waiverRequired': true,
        'parqClearanceStatus': 'MEDICAL_REVIEW_REQUIRED',
        'message': 'Firma el waiver',
      });
      expect(waiverBlocked.isWaiverBlocked, isTrue);

      final ownerActive = _sampleOrg(myRole: 'OWNER', myMembershipStatus: 'ACTIVE');
      final coachPending = _sampleOrg(myRole: 'COACH', myMembershipStatus: 'PENDING');
      final memberActive = _sampleOrg(myRole: 'MEMBER', myMembershipStatus: 'ACTIVE');
      expect(ownerActive.isKioskStaff, isTrue);
      expect(coachPending.isKioskStaff, isFalse);
      expect(memberActive.isKioskStaff, isFalse);
    });
  });

  // =========================================================================
  // GROUP 2: ClubHubScreen Enterprise v4.0
  // =========================================================================
  group('2. ClubHubScreen Enterprise v4.0', () {
    testWidgets(
      'Waiver PAR-Q+/ICE signing, URGENT sticky banner + read receipt, PT balance sheet, dual RGPD switches & public-only STOMP',
      (tester) async {
        final fakeRepo = _FakeV4OrgRepo();
        final ws = _WsHarness();
        final org = _sampleOrg(
          myRole: 'MEMBER',
          requireWaiverForAccess: true,
          myParqClearanceStatus: null,
          myPtCreditsRemaining: 6,
          myShareWellnessAggregate: true,
          myShareWellnessWithCoach: false,
        );
        final detail = OrganizationDetail(
          organization: org,
          occupancyPercent: 30,
          checkInsToday: 42,
          upcomingClasses: const [],
          announcements: [
            ClubAnnouncement.fromJson({
              'id': 77,
              'title': 'Cierre sala funcional 14:00',
              'content': 'Mantenimiento técnico preventivo.',
              'category': 'URGENT',
              'priority': 'URGENT',
              'pinned': true,
              'readByMe': false,
              'readCount': 14,
              'readRatePct': 70.0,
            }),
          ],
          leaderboard: const [],
        );

        await _pumpApp(
          tester,
          const ClubHubScreen(),
          logicalSize: const Size(430, 932),
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            webSocketServiceProvider.overrideWith((ref) => ws.attach(ref)),
            organizationRepositoryProvider.overrideWithValue(fakeRepo),
            myOrganizationsProvider.overrideWith((ref) async => [org]),
            organizationDetailProvider.overrideWith((ref, id) async => detail),
            currentWaiverProvider.overrideWith((ref, id) async => _sampleWaiverTemplate()),
            myPtPacksProvider.overrideWith((ref, id) async => _sampleMyPtPacks()),
            orgChallengesProvider.overrideWith((ref, id) async => const []),
            orgDirectoryProvider.overrideWith((ref) async => const []),
            clubPlansProvider.overrideWith((ref) async => const []),
            myCoachingPlanProvider.overrideWith(
              (ref, id) async => MyCoachingPlan.fromJson({'hasAssignedCoach': false}),
            ),
          ],
        );

        // 1. Strict STOMP public-only channel split
        expect(ws.subscribedDestinations, ['/topic/org/2/public']);
        expect(ws.subscribedDestinations, isNot(contains('/topic/org/2/staff')));
        expect(ws.subscribedDestinations, isNot(contains('/topic/boss')));

        // 2. Sticky URGENT banner visible & Mark-as-read action triggers repository
        expect(find.byKey(const Key('club_urgent_announcement_77')), findsOneWidget);
        await _ensureAndTap(tester, find.byKey(const Key('club_mark_ann_read_77')));
        expect(fakeRepo.markReadCalls, 1);
        expect(fakeRepo.lastMarkedReadAnnId, 77);

        // 3. PT Balance Pill displays count & opens My PT Packs obsidian sheet
        final ptPill = find.byKey(const Key('club_pt_balance_pill'));
        expect(ptPill, findsOneWidget);
        expect(find.textContaining('Mis sesiones PT: 6 disponibles'), findsOneWidget);
        await _ensureAndTap(tester, ptPill);
        expect(find.text('Bono 10 Sesiones PT'), findsOneWidget);
        expect(find.textContaining('Sesión fuerza tren inferior'), findsOneWidget);
        Navigator.of(tester.element(find.text('Bono 10 Sesiones PT'))).pop();
        await tester.pump(const Duration(milliseconds: 300));

        // 4. Unified RGPD Card shows both switches on GYM org & coach switch updates repo
        final coachSwitch = find.byKey(const Key('club_rgpd_coach_switch'));
        expect(find.byKey(const Key('club_rgpd_aggregate_switch')), findsOneWidget);
        await _ensureAndTap(tester, coachSwitch);
        expect(fakeRepo.lastShareWellnessWithCoach, isTrue);

        // 5. Required Waiver Banner -> opens Digital Waiver / PAR-Q+ / ICE sheet & submits
        expect(find.byKey(const Key('club_waiver_required_banner')), findsOneWidget);
        await _ensureAndTap(tester, find.text('Firmar Waiver & PAR-Q+'));

        await _ensureAndTap(tester, find.byKey(const Key('parq_q1_yes')));
        await tester.enterText(find.byKey(const Key('waiver_ice_name_field')), 'Laura Demo');
        await tester.enterText(find.byKey(const Key('waiver_ice_phone_field')), '+34 611 222 333');
        await tester.enterText(
          find.byKey(const Key('waiver_signature_name_field')),
          'Carlos Miembro',
        );
        await _ensureAndTap(tester, find.byKey(const Key('waiver_consent_checkbox')));
        await _ensureAndTap(tester, find.byKey(const Key('waiver_submit_button')));

        expect(fakeRepo.acceptWaiverCalls, 1);
        expect(fakeRepo.lastWaiverSignedName, 'Carlos Miembro');
        expect(fakeRepo.lastParqAnswers?['q1'], isTrue);
        expect(fakeRepo.lastIceName, 'Laura Demo');
        expect(fakeRepo.lastIcePhone, '+34 611 222 333');

        await _cleanup(tester);
      },
    );
  });

  // =========================================================================
  // GROUP 3: B2bDashboardScreen Enterprise v4.0
  // =========================================================================
  group('3. B2bDashboardScreen Enterprise v4.0', () {
    testWidgets(
      'FLAG_SECURE lifecycle, staff-only STOMP, Retention ROI + WIN offer + Playbooks + Batch + PENDING approve + Audit CSV/JSON + Waiver + Billing Cycle + White-Label + PT Packs',
      (tester) async {
        final fakeRepo = _FakeV4OrgRepo();
        final ws = _WsHarness();
        final securityCalls = <bool>[];
        const securityChannel = MethodChannel(ScreenSecurityService.channelName);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(securityChannel, (call) async {
          if (call.method == ScreenSecurityService.methodSetScreenSecure) {
            final args = call.arguments as Map<dynamic, dynamic>;
            securityCalls.add(args['enabled'] == true);
          }
          return null;
        });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(securityChannel, null);
        });

        final securityService = ScreenSecurityService(isSupportedOverride: true);
        final exportedFiles = <String>[];
        final org = _sampleOrg(subscriptionTier: 'PRO', billingCycle: 'MONTHLY');
        final dash = _sampleB2bDashboard(org: org);

        await _pumpApp(
          tester,
          B2bDashboardScreen(
            orgId: 2,
            exportRunner: ({
              required String filename,
              required String content,
              required bool openInBrowser,
            }) async {
              exportedFiles.add(filename);
              return ExportSaveResult(savedPath: '/tmp/$filename', opened: false);
            },
          ),
          logicalSize: const Size(1280, 960),
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            screenSecurityServiceProvider.overrideWithValue(securityService),
            webSocketServiceProvider.overrideWith((ref) => ws.attach(ref)),
            organizationRepositoryProvider.overrideWithValue(fakeRepo),
            b2bDashboardProvider.overrideWith((ref, id) async => dash),
            organizationDetailProvider.overrideWith(
              (ref, id) async => OrganizationDetail(
                organization: org,
                occupancyPercent: 30,
                checkInsToday: 38,
                upcomingClasses: const [],
                announcements: _sampleStaffAnnouncements(),
                leaderboard: const [],
              ),
            ),
            orgAnnouncementsProvider.overrideWith((ref, id) async => _sampleStaffAnnouncements()),
            retentionSummaryProvider.overrideWith((ref, id) async => _sampleRetentionSummary()),
            retentionPlaybooksProvider
                .overrideWith((ref, id) async => _sampleRetentionSummary().playbooks),
            waiverComplianceProvider.overrideWith((ref, id) async => _sampleWaiverCompliance()),
            currentWaiverProvider.overrideWith((ref, id) async => _sampleWaiverTemplate(signed: true)),
            auditLogPageProvider.overrideWith((ref, p) async => _sampleAuditPage()),
            ptPacksProvider.overrideWith((ref, p) async => _samplePtPacks()),
            ptRevenueForecastProvider.overrideWith((ref, id) async => _samplePtForecast()),
            clubPlansProvider.overrideWith((ref) async => [
                  SubscriptionPlan.fromJson({
                    'tier': 'PRO',
                    'name': 'Pro Club',
                    'monthlyPriceEur': 149.0,
                    'annualPriceEur': 1428.0,
                    'maxMemberSeats': 500,
                    'features': ['Radar IA de Retención', 'Coaching CRM'],
                  }),
                ]),
            orgSitesProvider.overrideWith((ref, id) async => const []),
            orgQuotesProvider.overrideWith((ref, id) async => const []),
            coachingRosterProvider.overrideWith(
              (ref, p) async => CoachingRoster.fromJson({
                'totalClients': 1,
                'assignedClients': 1,
                'unassignedClients': 0,
                'highRiskClients': 1,
                'coaches': const [],
                'clients': const [],
              }),
            ),
            coachingAnalyticsProvider.overrideWith(
              (ref, id) async => CoachingAnalytics.fromJson({
                'totalClients': 1,
                'assignedClients': 1,
                'avgAdherencePct': 78.0,
                'avgRecovery': 80,
                'coaches': const [],
              }),
            ),
            coachingTemplatesProvider.overrideWith((ref, id) async => const []),
          ],
        );

        // 1. FLAG_SECURE acquired on mount + strict staff-only STOMP
        expect(securityService.isSecured, isTrue);
        expect(securityCalls, [true]);
        expect(ws.subscribedDestinations, ['/topic/org/2/staff']);
        expect(ws.subscribedDestinations, isNot(contains('/topic/boss')));

        // 2. Tab 1 (Retención IA): ROI proof, PENDING approval, WIN-XXXXX offer, Playbooks, Batch Outreach
        await _ensureAndTap(tester, find.text('Retención IA'));
        expect(find.byKey(const Key('retention_roi_proof_strip')), findsOneWidget);
        expect(find.textContaining('MRR RESCATADO'), findsOneWidget);

        await _ensureAndTap(tester, find.byKey(const Key('retention_filter_PENDING')));
        await _ensureAndTap(tester, find.byKey(const Key('approve_pending_member_32')));
        expect(fakeRepo.updateMemberCalls, 1);
        expect(fakeRepo.lastUpdatedMemberUserId, 32);
        expect(fakeRepo.lastUpdatedMemberStatus, 'ACTIVE');

        await _ensureAndTap(tester, find.byKey(const Key('retention_filter_ALL')));
        await _ensureAndTap(tester, find.byKey(const Key('winback_offer_btn_31')));
        await _ensureAndTap(tester, find.byKey(const Key('winback_type_DISCOUNT_20')));
        await _ensureAndTap(tester, find.byKey(const Key('winback_send_btn')));
        expect(fakeRepo.sendOfferCalls, 1);
        expect(fakeRepo.lastOfferUserId, 31);
        expect(fakeRepo.lastOfferType, 'DISCOUNT_20');

        await _ensureAndTap(tester, find.byKey(const Key('retention_playbooks_btn')));
        await _ensureAndTap(tester, find.byKey(const Key('playbook_toggle_INACTIVE_14D')));
        expect(fakeRepo.upsertPlaybookCalls, 1);
        expect(fakeRepo.lastPlaybookTrigger, 'INACTIVE_14D');
        expect(fakeRepo.lastPlaybookActive, isFalse);
        Navigator.of(tester.element(find.byKey(const Key('playbook_toggle_INACTIVE_14D')))).pop();
        await tester.pump(const Duration(milliseconds: 300));

        await _ensureAndTap(tester, find.byKey(const Key('retention_batch_outreach_btn')));
        await _ensureAndTap(tester, find.byKey(const Key('batch_outreach_submit_btn')));
        expect(fakeRepo.batchOutreachCalls, 1);

        // 3. Tab 2 (QR & Clases): Announcements v2 pin, Waiver compliance + template edit + clearance, Audit CSV & JSON
        await _ensureAndTap(tester, find.text('QR & Clases'));
        await _ensureAndTap(tester, find.byKey(const Key('ann_pin_btn_10')));
        expect(fakeRepo.updateAnnCalls, 1);
        expect(fakeRepo.lastUpdatedAnnPinned, isTrue);

        expect(find.byKey(const Key('waiver_compliance_section')), findsOneWidget);
        await _ensureAndTap(tester, find.byKey(const Key('edit_waiver_template_btn')));
        await tester.enterText(
          find.byKey(const Key('waiver_tpl_title_field')),
          'Waiver Enterprise v3',
        );
        await _ensureAndTap(tester, find.byKey(const Key('waiver_tpl_save_btn')));
        expect(fakeRepo.updateWaiverTemplateCalls, 1);
        expect(fakeRepo.lastWaiverTitle, 'Waiver Enterprise v3');

        await _ensureAndTap(tester, find.byKey(const Key('clear_medical_hold_31')));
        expect(fakeRepo.updateClearanceCalls, 1);
        expect(fakeRepo.lastClearedUserId, 31);
        expect(fakeRepo.lastClearanceStatus, 'CLEARED');

        expect(find.byKey(const Key('audit_log_viewer_section')), findsOneWidget);
        await _ensureAndTap(tester, find.byKey(const Key('audit_export_csv_btn')));
        await _ensureAndTap(tester, find.byKey(const Key('audit_export_json_btn')));
        expect(fakeRepo.exportAuditCalls, 2);
        expect(exportedFiles, contains('iron-forge-madrid-audit-log.csv'));
        expect(exportedFiles, contains('iron-forge-madrid-audit-log.json'));

        // 4. Tab 3 (Licencia SaaS): Same-tier MONTHLY -> ANNUAL + White-Label v4.0 settings
        await _ensureAndTap(tester, find.text('Licencia SaaS'));
        await _ensureAndTap(tester, find.byKey(const Key('billing_cycle_annual_chip')));
        await _ensureAndTap(tester, find.byKey(const Key('switch_billing_cycle_PRO')));
        expect(fakeRepo.lastSubTier, 'PRO');
        expect(fakeRepo.lastSubBillingCycle, 'ANNUAL');

        await tester.enterText(
          find.byKey(const Key('wl_billing_email_field')),
          'cfo@ironforge.es',
        );
        await tester.enterText(find.byKey(const Key('wl_late_cancel_field')), '6');
        await _ensureAndTap(tester, find.byKey(const Key('wl_save_btn')));
        expect(fakeRepo.lastSubBillingEmail, 'cfo@ironforge.es');
        expect(fakeRepo.lastSubLateCancelHours, 6);

        // 5. Tab 4 (Coaching CRM): PT Packs ledger, upsell banner, consume, adjust, create
        await _ensureAndTap(tester, find.text('Coaching CRM'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('pt_packs_ledger_section')), findsOneWidget);
        expect(find.byKey(const Key('pt_low_balance_upsell_banner')), findsOneWidget);

        await _ensureAndTap(tester, find.byKey(const Key('consume_pt_pack_401')));
        expect(fakeRepo.consumePtPackCalls, 1);
        expect(fakeRepo.lastConsumedPackId, 401);

        await _ensureAndTap(tester, find.byKey(const Key('adjust_pt_pack_401')));
        await tester.enterText(find.byKey(const Key('pt_adjust_delta_field')), '+2');
        await tester.enterText(
          find.byKey(const Key('pt_adjust_reason_field')),
          'Compensación incidencia',
        );
        await _ensureAndTap(tester, find.byKey(const Key('pt_adjust_submit_btn')));
        expect(fakeRepo.adjustPtPackCalls, 1);
        expect(fakeRepo.lastAdjustedDelta, 2);

        await _ensureAndTap(tester, find.byKey(const Key('new_pt_pack_btn')));
        await tester.enterText(find.byKey(const Key('pt_pack_name_field')), 'Bono 20 PT VIP');
        await _ensureAndTap(tester, find.byKey(const Key('pt_pack_create_submit_btn')));
        expect(fakeRepo.createPtPackCalls, 1);
        expect(fakeRepo.lastPtPackName, 'Bono 20 PT VIP');

        // 6. Dispose releases FLAG_SECURE
        await _cleanup(tester);
        expect(securityService.isSecured, isFalse);
        expect(securityCalls, [true, false]);
      },
    );

    testWidgets('STARTER tier renders upgrade teaser gracefully on 403 PLAN_UPGRADE_REQUIRED',
        (tester) async {
      final ws = _WsHarness();
      final starterOrg = _sampleOrg(subscriptionTier: 'STARTER');
      final dash = _sampleB2bDashboard(org: starterOrg);

      await _pumpApp(
        tester,
        const B2bDashboardScreen(orgId: 2),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          webSocketServiceProvider.overrideWith((ref) => ws.attach(ref)),
          b2bDashboardProvider.overrideWith((ref, id) async => dash),
          retentionSummaryProvider.overrideWith((ref, id) async {
            throw DioException(
              requestOptions: RequestOptions(path: '/organizations/2/retention/summary'),
              type: DioExceptionType.badResponse,
              response: Response(
                requestOptions: RequestOptions(path: '/organizations/2/retention/summary'),
                statusCode: 403,
                data: {
                  'code': 'PLAN_UPGRADE_REQUIRED',
                  'requiredTier': 'PRO',
                  'error': 'Requiere plan PRO',
                },
              ),
            );
          }),
          clubPlansProvider.overrideWith((ref) async => const []),
        ],
      );

      await _ensureAndTap(tester, find.text('Retención IA'));
      expect(find.byKey(const Key('retention_starter_teaser')), findsOneWidget);
      // Roster remains accessible despite 403 on Retention IA summary!
      expect(find.textContaining('Carlos Riesgo'), findsOneWidget);
      await _cleanup(tester);
    });

    testWidgets('CORPORATE HR tab exposes searchable Employee Directory sub-view & approval action',
        (tester) async {
      final fakeRepo = _FakeV4OrgRepo();
      final ws = _WsHarness();
      final corpOrg = _sampleOrg(orgType: 'CORPORATE', name: 'Acme Health Corp');
      final dash = _sampleB2bDashboard(org: corpOrg);

      await _pumpApp(
        tester,
        const B2bDashboardScreen(orgId: 2),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          webSocketServiceProvider.overrideWith((ref) => ws.attach(ref)),
          organizationRepositoryProvider.overrideWithValue(fakeRepo),
          b2bDashboardProvider.overrideWith((ref, id) async => dash),
          hrDashboardProvider.overrideWith(
            (ref, id) async => HrDashboard.fromJson({
              'organizationId': 2,
              'organizationName': 'Acme Health Corp',
              'totalEmployees': 80,
              'activeEmployees14d': 62,
              'activeParticipationPct': 77.5,
              'optedInEmployees': 54,
              'kAnonymityThreshold': 5,
              'departments': const [],
            }),
          ),
          clubPlansProvider.overrideWith((ref) async => const []),
        ],
      );

      await _ensureAndTap(tester, find.text('Bienestar RRHH'));
      expect(find.byKey(const Key('hr_directory_subview_chip')), findsOneWidget);
      await _ensureAndTap(tester, find.byKey(const Key('hr_directory_subview_chip')));
      expect(find.byKey(const Key('hr_directory_list')), findsOneWidget);

      await _ensureAndTap(tester, find.byKey(const Key('hr_approve_member_32')));
      expect(fakeRepo.updateMemberCalls, 1);
      expect(fakeRepo.lastUpdatedMemberUserId, 32);
      expect(fakeRepo.lastUpdatedMemberStatus, 'ACTIVE');

      await _cleanup(tester);
    });
  });

  // =========================================================================
  // GROUP 4: ReceptionKioskScreen Enterprise v4.0
  // =========================================================================
  group('4. ReceptionKioskScreen Enterprise v4.0', () {
    testWidgets('Staff guard blocks non-staff MEMBER and never subscribes to /staff STOMP',
        (tester) async {
      final ws = _WsHarness();
      final memberOrg = _sampleOrg(myRole: 'MEMBER', myMembershipStatus: 'ACTIVE');

      await _pumpApp(
        tester,
        const ReceptionKioskScreen(orgId: 2),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          webSocketServiceProvider.overrideWith((ref) => ws.attach(ref)),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: memberOrg,
              occupancyPercent: 20,
              checkInsToday: 12,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
        ],
      );

      expect(find.textContaining('Acceso restringido'), findsOneWidget);
      expect(ws.subscribedDestinations, isEmpty);
      await _cleanup(tester);
    });

    testWidgets(
      'Active staff handles WAIVER_REQUIRED + audited override, redeems WIN-XXXXX, and scrolls 15 EN SALA members',
      (tester) async {
        final fakeRepo = _FakeV4OrgRepo();
        final ws = _WsHarness();
        fakeRepo.nextCheckInResult = CheckInResult.fromJson({
          'accessGranted': false,
          'action': 'WAIVER_REQUIRED',
          'waiverRequired': true,
          'parqClearanceStatus': 'PENDING',
          'memberUserId': 31,
          'memberName': 'Carlos Riesgo',
          'currentOccupancy': 15,
          'maxCapacity': 80,
          'occupancyPercent': 19,
          'message': 'Debe firmar la exención digital antes de acceder.',
        });

        final staffOrg = _sampleOrg(myRole: 'COACH', myMembershipStatus: 'ACTIVE');
        final manyInsideMembers = List.generate(
          15,
          (i) => OrganizationMemberItem.fromJson({
            'userId': 100 + i,
            'username': 'socio_$i',
            'displayName': 'Socio En Sala #$i',
            'role': 'MEMBER',
            'membershipStatus': 'ACTIVE',
            'planName': 'Mensual',
            'currentlyInside': true,
            'passToken': 'CGPASS:2:${100 + i}:TOK',
          }),
        );

        await _pumpApp(
          tester,
          const ReceptionKioskScreen(orgId: 2),
          logicalSize: const Size(1280, 900),
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            webSocketServiceProvider.overrideWith((ref) => ws.attach(ref)),
            organizationRepositoryProvider.overrideWithValue(fakeRepo),
            organizationDetailProvider.overrideWith(
              (ref, id) async => OrganizationDetail(
                organization: staffOrg,
                occupancyPercent: 19,
                checkInsToday: 28,
                upcomingClasses: const [],
                announcements: const [],
                leaderboard: const [],
              ),
            ),
            b2bDashboardProvider.overrideWith(
              (ref, id) async => _sampleB2bDashboard(org: staffOrg, members: manyInsideMembers),
            ),
          ],
        );

        expect(ws.subscribedDestinations, ['/topic/org/2/staff']);
        expect(find.byKey(const Key('kiosk_live_roster_list')), findsOneWidget);
        expect(find.text('EN SALA (15)'), findsOneWidget);

        // Scan pass -> WAIVER_REQUIRED red banner -> Audited Override confirm
        await tester.enterText(
          find.widgetWithText(TextField, 'CGPASS:... o código de pase (Enter para fichar)'),
          'CGPASS:2:31:CARLOS',
        );
        await _ensureAndTap(tester, find.text('Registrar entrada'));
        expect(find.text('WAIVER REQUERIDO'), findsOneWidget);

        await _ensureAndTap(tester, find.text('Autorizar entrada (Override auditado)'));
        final confirmCard = find.byKey(const Key('obsidian_confirm_dialog_card'));
        expect(confirmCard, findsOneWidget);
        await _ensureAndTap(
          tester,
          find.descendant(of: confirmCard, matching: find.text('Confirmar override')),
        );
        expect(fakeRepo.checkInOverrideCalls, 1);
        expect(fakeRepo.lastOverridePassCode, 'CGPASS:2:31:CARLOS');
        expect(fakeRepo.lastOverrideMemberUserId, isNull);
        expect(fakeRepo.lastOverrideMethod, 'KIOSK');
        expect(find.text('ACCESO CONCEDIDO'), findsOneWidget);

        // Redeem WIN-7X9KP offer
        await tester.enterText(find.widgetWithText(TextField, 'WIN-7X9KP'), 'win-7x9kp');
        await _ensureAndTap(tester, find.text('Canjear'));
        expect(fakeRepo.redeemOfferCalls, 1);
        expect(fakeRepo.lastRedeemedCode, 'WIN-7X9KP');
        expect(find.textContaining('WIN-7X9KP canjeada · Carlos Riesgo'), findsOneWidget);

        await _cleanup(tester);
      },
    );
  });

  // =========================================================================
  // GROUP 5: GymWallboardScreen Enterprise v4.0
  // =========================================================================
  group('5. GymWallboardScreen Enterprise v4.0', () {
    testWidgets(
      'Subscribes strictly to /public (no /topic/boss or /staff), renders real orgType & auto-rotates announcements every 12s',
      (tester) async {
        final ws = _WsHarness();
        final wb = WallboardData.fromJson({
          'organizationId': 2,
          'name': 'Pulse Studio Barcelona',
          'orgType': 'STUDIO',
          'tagline': 'Entrenamiento Personal Élite',
          'brandColor': '#F97316',
          'secondaryColor': '#06B6D4',
          'liveOccupancy': 12,
          'maxCapacity': 24,
          'occupancyPercent': 50,
          'checkInsToday': 44,
          'upcomingClasses': const [],
          'leaderboard': const [],
          'announcements': [
            {
              'id': 1,
              'title': 'Aviso Rotación Uno',
              'content': 'Nuevo material de halterofilia.',
              'category': 'GENERAL',
              'pinned': true,
            },
            {
              'id': 2,
              'title': 'Aviso Rotación Dos',
              'content': 'Taller de movilidad este sábado.',
              'category': 'EVENT',
              'pinned': false,
            },
          ],
        });

        await _pumpApp(
          tester,
          const GymWallboardScreen(orgId: 2),
          logicalSize: const Size(1280, 720),
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            webSocketServiceProvider.overrideWith((ref) => ws.attach(ref)),
            wallboardProvider.overrideWith((ref, id) async => wb),
          ],
        );

        expect(ws.subscribedDestinations, ['/topic/org/2/public']);
        expect(ws.subscribedDestinations, isNot(contains('/topic/boss')));
        expect(ws.subscribedDestinations, isNot(contains('/topic/org/2/staff')));

        // Real orgType badge for STUDIO
        expect(find.textContaining('ESTUDIO'), findsWidgets);

        // Announcement #1 active initially -> rotates to #2 after 12 seconds
        expect(find.byKey(const ValueKey('wb_ann_1_0')), findsOneWidget);
        await tester.pump(const Duration(seconds: 12));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byKey(const ValueKey('wb_ann_2_1')), findsOneWidget);

        await _cleanup(tester);
      },
    );
  });

  // =========================================================================
  // GROUP 6: ClientDossierScreen Enterprise v4.0
  // =========================================================================
  group('6. ClientDossierScreen Enterprise v4.0', () {
    testWidgets(
      'FLAG_SECURE lifecycle, Waiver clearance, PT pack consume/create, V10 Mesocycle, 90d analytics, body measurements & explicit clearFields',
      (tester) async {
        final fakeOrgRepo = _FakeV4OrgRepo();
        final fakeCoachingRepo = _FakeV4CoachingRepo();
        final securityCalls = <bool>[];
        const securityChannel = MethodChannel(ScreenSecurityService.channelName);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(securityChannel, (call) async {
          if (call.method == ScreenSecurityService.methodSetScreenSecure) {
            final args = call.arguments as Map<dynamic, dynamic>;
            securityCalls.add(args['enabled'] == true);
          }
          return null;
        });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(securityChannel, null);
        });
        final securityService = ScreenSecurityService(isSupportedOverride: true);
        final org = _sampleOrg(myRole: 'OWNER', myMembershipStatus: 'ACTIVE');
        final dossier = _sampleDossier(wellnessConsentGranted: true);

        await _pumpApp(
          tester,
          const ClientDossierScreen(orgId: 2, userId: 31),
          logicalSize: const Size(520, 960),
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            screenSecurityServiceProvider.overrideWithValue(securityService),
            organizationRepositoryProvider.overrideWithValue(fakeOrgRepo),
            coachingRepositoryProvider.overrideWithValue(fakeCoachingRepo),
            clientDossierProvider.overrideWith((ref, p) async => dossier),
            organizationDetailProvider.overrideWith(
              (ref, id) async => OrganizationDetail(
                organization: org,
                occupancyPercent: 30,
                checkInsToday: 22,
                upcomingClasses: const [],
                announcements: const [],
                leaderboard: const [],
              ),
            ),
            coachingTemplatesProvider.overrideWith((ref, id) async => const []),
          ],
        );

        expect(securityService.isSecured, isTrue);

        // 1. Waiver / PAR-Q+ / ICE card + 1-tap Medical Clearance
        expect(find.textContaining('Elena Riesgo'), findsOneWidget);
        await _ensureAndTap(tester, find.text('Aprobar aptitud médica'));
        final confirmCard = find.byKey(const Key('obsidian_confirm_dialog_card'));
        expect(confirmCard, findsOneWidget);
        await _ensureAndTap(
          tester,
          find.descendant(of: confirmCard, matching: find.text('Aprobar aptitud')),
        );
        expect(fakeOrgRepo.updateClearanceCalls, 1);
        expect(fakeOrgRepo.lastClearedUserId, 31);
        expect(fakeOrgRepo.lastClearanceStatus, 'CLEARED');

        // 2. PT Packs consume & create
        await _ensureAndTap(tester, find.text('-1 Sesión'));
        expect(fakeOrgRepo.consumePtPackCalls, 1);
        expect(fakeOrgRepo.lastConsumedPackId, 401);

        await _ensureAndTap(tester, find.text('+ Nuevo bono PT'));
        await _ensureAndTap(tester, find.text('Crear bono PT'));
        expect(fakeOrgRepo.createPtPackCalls, 1);

        // 3. V10 Mesocycle, 90d check-in analytics & consent-gated body measurements visible
        expect(find.text('Hipertrofia V10 Élite'), findsOneWidget);
        expect(find.text('34'), findsOneWidget);
        expect(find.textContaining('Tarde (18:00-21:00)'), findsOneWidget);
        expect(find.textContaining('82.4'), findsWidgets);

        // 4. Explicit clearFields in _EditClientGoalsSheet
        await _ensureAndTap(tester, find.text('Editar'));
        await _ensureAndTap(tester, find.byTooltip('Limpiar peso objetivo'));
        await _ensureAndTap(tester, find.byTooltip('Limpiar calorías'));
        await _ensureAndTap(tester, find.text('Guardar y sincronizar Wellness'));

        expect(fakeCoachingRepo.updateGoalsCalls, 1);
        expect(fakeCoachingRepo.lastClearFields, containsAll(['targetWeightKg', 'targetCalories']));
        expect(fakeCoachingRepo.lastTargetWeightKg, isNull);
        expect(fakeCoachingRepo.lastTargetCalories, isNull);

        await _cleanup(tester);
        expect(securityService.isSecured, isFalse);
        expect(securityCalls, [true, false]);
      },
    );

    testWidgets('ClientDossierScreen hides body measurements when wellnessConsentGranted == false',
        (tester) async {
      final dossierPrivate = _sampleDossier(wellnessConsentGranted: false);
      final org = _sampleOrg(myRole: 'COACH', myMembershipStatus: 'ACTIVE');

      await _pumpApp(
        tester,
        const ClientDossierScreen(orgId: 2, userId: 31),
        logicalSize: const Size(520, 960),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          clientDossierProvider.overrideWith((ref, p) async => dossierPrivate),
          organizationDetailProvider.overrideWith(
            (ref, id) async => OrganizationDetail(
              organization: org,
              occupancyPercent: 20,
              checkInsToday: 10,
              upcomingClasses: const [],
              announcements: const [],
              leaderboard: const [],
            ),
          ),
          coachingTemplatesProvider.overrideWith((ref, id) async => const []),
        ],
      );

      expect(find.textContaining('82.4'), findsNothing);
      expect(find.textContaining('Privacidad RGPD'), findsOneWidget);
      await _cleanup(tester);
    });
  });

  // =========================================================================
  // GROUP 7: Adversarial Deep-Review Regressions & Enterprise Contract Guards
  // =========================================================================
  group('7. Adversarial Review Fixes (Exports, Audit, RBAC, Editors, Races & Ref-Counting)', () {
    test('Export captive-portal guards reject <script>, <?xml>, empty & non-JSON payloads',
        () async {
      Future<void> expectRejected(String body, Future<String> Function(OrganizationRepository) fn) async {
        final dio = Dio(BaseOptions(baseUrl: 'http://localhost:8080/api'));
        dio.httpClientAdapter = _StaticBodyAdapter(body);
        await expectLater(
          fn(OrganizationRepository(dio)),
          throwsA(
            isA<DioException>().having(
              (e) => e.message,
              'message',
              contains(captivePortalErrorMessage),
            ),
          ),
        );
      }

      await expectRejected('   ', (r) => r.exportAuditLogs(2, format: 'csv'));
      await expectRejected('<script>location.href="/portal"</script>',
          (r) => r.exportAuditLogs(2, format: 'csv'));
      await expectRejected('<?xml version="1.0"?><error/>',
          (r) => r.exportKpiCsv(2));
      await expectRejected('plain text not json',
          (r) => r.exportAuditLogs(2, format: 'json'));
      await expectRejected('{"not":"array"}',
          (r) => r.exportAuditLogs(2, format: 'json'));
      await expectRejected('not a json object',
          (r) => r.exportHrReport(2, format: 'json'));
      await expectRejected('   ', (r) => r.exportExecutiveReportHtml(2));
      await expectRejected('', (r) => r.exportQrPosterHtml(2));

      // Valid JSON array/object payloads pass cleanly
      final validJsonListDio = Dio(BaseOptions(baseUrl: 'http://localhost:8080/api'))
        ..httpClientAdapter = _StaticBodyAdapter('[{"id":1,"action":"KIOSK_WAIVER_OVERRIDDEN"}]');
      expect(
        await OrganizationRepository(validJsonListDio).exportAuditLogs(2, format: 'json'),
        contains('KIOSK_WAIVER_OVERRIDDEN'),
      );

      final validJsonMapDio = Dio(BaseOptions(baseUrl: 'http://localhost:8080/api'))
        ..httpClientAdapter = _StaticBodyAdapter('{"organizationId":2,"totalEmployees":40}');
      expect(
        await OrganizationRepository(validJsonMapDio).exportHrReport(2, format: 'json'),
        contains('"totalEmployees":40'),
      );
    });

    testWidgets(
      'Audit Log Viewer sends exact Wave 9B action & actor filters, resets page to 0, renders target/metadata & handles 403/500 cleanly',
      (tester) async {
        final queries = <AuditLogQueryParams>[];
        final ws = _WsHarness();
        final org = _sampleOrg(myRole: 'OWNER', subscriptionTier: 'PRO');
        final staffAndMembers = [
          OrganizationMemberItem.fromJson({
            'userId': 1,
            'username': 'ana_owner',
            'displayName': 'Ana Owner',
            'role': 'OWNER',
            'membershipStatus': 'ACTIVE',
          }),
          OrganizationMemberItem.fromJson({
            'userId': 31,
            'username': 'carlos_risk',
            'displayName': 'Carlos Riesgo',
            'role': 'MEMBER',
            'membershipStatus': 'ACTIVE',
            'churnRiskLevel': 'HIGH',
            'churnRiskScore': 88,
          }),
        ];
        final dash = _sampleB2bDashboard(org: org, members: staffAndMembers);

        await _pumpApp(
          tester,
          const B2bDashboardScreen(orgId: 2),
          logicalSize: const Size(1280, 960),
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            webSocketServiceProvider.overrideWith((ref) => ws.attach(ref)),
            b2bDashboardProvider.overrideWith((ref, id) async => dash),
            organizationDetailProvider.overrideWith(
              (ref, id) async => OrganizationDetail(
                organization: org,
                occupancyPercent: 30,
                checkInsToday: 38,
                upcomingClasses: const [],
                announcements: const [],
                leaderboard: const [],
              ),
            ),
            orgAnnouncementsProvider.overrideWith((ref, id) async => const []),
            waiverComplianceProvider.overrideWith((ref, id) async => _sampleWaiverCompliance()),
            auditLogPageProvider.overrideWith((ref, p) async {
              queries.add(p);
              return _sampleAuditPage(page: p.page, totalPages: 2, totalElements: 20);
            }),
            clubPlansProvider.overrideWith((ref) async => const []),
          ],
        );

        await _ensureAndTap(tester, find.text('QR & Clases'));
        expect(find.byKey(const Key('audit_log_viewer_section')), findsOneWidget);
        expect(find.textContaining('Objetivo: MEMBER #31'), findsOneWidget);
        expect(find.textContaining('"method":"KIOSK"'), findsOneWidget);

        // Advance to page 1, then change action filter -> must pass exact Wave 9B action & reset page to 0
        await _ensureAndTap(tester, find.byKey(const Key('audit_next_page_btn')));
        expect(queries.last.page, 1);

        await _ensureAndTap(tester, find.byKey(const Key('audit_filter_KIOSK_WAIVER_OVERRIDDEN')));
        expect(queries.last.action, 'KIOSK_WAIVER_OVERRIDDEN');
        expect(queries.last.page, 0);

        // Select staff actor filter chip -> passes actorUserId == 1 & resets page to 0
        await _ensureAndTap(tester, find.byKey(const Key('audit_actor_1')));
        expect(queries.last.actorUserId, 1);
        expect(queries.last.page, 0);

        await _cleanup(tester);

        // 403 PLAN_UPGRADE_REQUIRED renders upgrade card (not silent SizedBox.shrink)
        await _pumpApp(
          tester,
          const B2bDashboardScreen(orgId: 2),
          logicalSize: const Size(1280, 960),
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            webSocketServiceProvider.overrideWith((ref) => ws.attach(ref)),
            b2bDashboardProvider.overrideWith((ref, id) async => dash),
            organizationDetailProvider.overrideWith(
              (ref, id) async => OrganizationDetail(
                organization: org,
                occupancyPercent: 30,
                checkInsToday: 38,
                upcomingClasses: const [],
                announcements: const [],
                leaderboard: const [],
              ),
            ),
            orgAnnouncementsProvider.overrideWith((ref, id) async => const []),
            waiverComplianceProvider.overrideWith((ref, id) async => _sampleWaiverCompliance()),
            auditLogPageProvider.overrideWith((ref, p) async {
              throw DioException(
                requestOptions: RequestOptions(path: '/organizations/2/audit-logs'),
                type: DioExceptionType.badResponse,
                response: Response(
                  requestOptions: RequestOptions(path: '/organizations/2/audit-logs'),
                  statusCode: 403,
                  data: {
                    'code': 'PLAN_UPGRADE_REQUIRED',
                    'requiredTier': 'PRO',
                    'error': 'La auditoría inmutable requiere Plan Pro',
                  },
                ),
              );
            }),
            clubPlansProvider.overrideWith((ref) async => const []),
          ],
        );

        await _ensureAndTap(tester, find.text('QR & Clases'));
        expect(find.byKey(const Key('audit_log_upgrade_card')), findsOneWidget);
        await _cleanup(tester);

        // 500 error renders retryable error card (not silent SizedBox.shrink)
        await _pumpApp(
          tester,
          const B2bDashboardScreen(orgId: 2),
          logicalSize: const Size(1280, 960),
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            webSocketServiceProvider.overrideWith((ref) => ws.attach(ref)),
            b2bDashboardProvider.overrideWith((ref, id) async => dash),
            organizationDetailProvider.overrideWith(
              (ref, id) async => OrganizationDetail(
                organization: org,
                occupancyPercent: 30,
                checkInsToday: 38,
                upcomingClasses: const [],
                announcements: const [],
                leaderboard: const [],
              ),
            ),
            orgAnnouncementsProvider.overrideWith((ref, id) async => const []),
            waiverComplianceProvider.overrideWith((ref, id) async => _sampleWaiverCompliance()),
            auditLogPageProvider.overrideWith((ref, p) async {
              throw DioException(
                requestOptions: RequestOptions(path: '/organizations/2/audit-logs'),
                type: DioExceptionType.badResponse,
                response: Response(
                  requestOptions: RequestOptions(path: '/organizations/2/audit-logs'),
                  statusCode: 500,
                  data: {'error': 'Error interno temporal'},
                ),
              );
            }),
            clubPlansProvider.overrideWith((ref) async => const []),
          ],
        );

        await _ensureAndTap(tester, find.text('QR & Clases'));
        expect(find.byKey(const Key('audit_log_error_card')), findsOneWidget);
        expect(find.byKey(const Key('audit_log_retry_btn')), findsOneWidget);
        await _cleanup(tester);
      },
    );

    testWidgets(
      'Non-admin COACH RBAC hides admin-only medical clearance, PT adjust & playbook edits, and non-staff MEMBER never subscribes to /staff STOMP',
      (tester) async {
        final ws = _WsHarness();
        final coachOrg = _sampleOrg(myRole: 'COACH', myMembershipStatus: 'ACTIVE');
        final dash = _sampleB2bDashboard(org: coachOrg);

        await _pumpApp(
          tester,
          const B2bDashboardScreen(orgId: 2),
          logicalSize: const Size(1280, 960),
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            webSocketServiceProvider.overrideWith((ref) => ws.attach(ref)),
            b2bDashboardProvider.overrideWith((ref, id) async => dash),
            organizationDetailProvider.overrideWith(
              (ref, id) async => OrganizationDetail(
                organization: coachOrg,
                occupancyPercent: 30,
                checkInsToday: 38,
                upcomingClasses: const [],
                announcements: const [],
                leaderboard: const [],
              ),
            ),
            orgAnnouncementsProvider.overrideWith((ref, id) async => const []),
            retentionSummaryProvider.overrideWith((ref, id) async => _sampleRetentionSummary()),
            retentionPlaybooksProvider
                .overrideWith((ref, id) async => _sampleRetentionSummary().playbooks),
            waiverComplianceProvider.overrideWith((ref, id) async => _sampleWaiverCompliance()),
            ptPacksProvider.overrideWith((ref, p) async => _samplePtPacks()),
            ptRevenueForecastProvider.overrideWith((ref, id) async => _samplePtForecast()),
            coachingRosterProvider.overrideWith(
              (ref, p) async => CoachingRoster.fromJson({
                'totalClients': 1,
                'assignedClients': 1,
                'unassignedClients': 0,
                'highRiskClients': 1,
                'coaches': const [],
                'clients': const [],
              }),
            ),
            coachingAnalyticsProvider.overrideWith(
              (ref, id) async => CoachingAnalytics.fromJson({
                'totalClients': 1,
                'assignedClients': 1,
                'avgAdherencePct': 78.0,
                'avgRecovery': 80,
                'coaches': const [],
              }),
            ),
            coachingTemplatesProvider.overrideWith((ref, id) async => const []),
          ],
        );

        // COACH in Retención IA: Playbooks sheet is read-only (toggle disabled, edit hidden)
        await _ensureAndTap(tester, find.text('Retención IA'));
        await _ensureAndTap(tester, find.byKey(const Key('retention_playbooks_btn')));
        final toggle = tester.widget<SwitchListTile>(
          find.byKey(const Key('playbook_toggle_INACTIVE_14D')),
        );
        expect(toggle.onChanged, isNull);
        expect(find.byKey(const Key('playbook_edit_INACTIVE_14D')), findsNothing);
        Navigator.of(tester.element(find.byKey(const Key('playbook_toggle_INACTIVE_14D')))).pop();
        await tester.pump(const Duration(milliseconds: 300));

        // COACH in QR & Clases: clear_medical_hold_31 button is hidden, shows REV. ADMIN tag
        await _ensureAndTap(tester, find.text('QR & Clases'));
        expect(find.byKey(const Key('clear_medical_hold_31')), findsNothing);
        expect(find.text('REV. ADMIN'), findsOneWidget);

        // COACH in Coaching CRM: adjust_pt_pack_401 button is hidden
        await _ensureAndTap(tester, find.text('Coaching CRM'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('consume_pt_pack_401')), findsOneWidget);
        expect(find.byKey(const Key('adjust_pt_pack_401')), findsNothing);
        await _cleanup(tester);

        // COACH on ClientDossierScreen: clear medical button hidden & 0 € masked price NOT shown
        final coachDossier = ClientDossier(
          organizationId: 2,
          userId: 31,
          username: 'carlos_risk',
          displayName: 'Carlos Riesgo',
          membershipStatus: 'ACTIVE',
          waiverStatus: 'MEDICAL_REVIEW_REQUIRED',
          parqRiskFlagged: true,
          emergencyContactName: 'Elena Riesgo',
          ptCreditsRemaining: 2,
          activePtPacks: [
            PtSessionPack.fromJson({
              'id': 401,
              'organizationId': 2,
              'userId': 31,
              'memberName': 'Carlos Riesgo',
              'packName': 'Bono 10 PT',
              'totalCredits': 10,
              'remainingCredits': 2,
              'priceEur': null, // Backend masks priceEur for non-admin coaches
              'status': 'ACTIVE',
            }),
          ],
        );
        await _pumpApp(
          tester,
          const ClientDossierScreen(orgId: 2, userId: 31),
          logicalSize: const Size(520, 960),
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            clientDossierProvider.overrideWith((ref, p) async => coachDossier),
            organizationDetailProvider.overrideWith(
              (ref, id) async => OrganizationDetail(
                organization: coachOrg,
                occupancyPercent: 20,
                checkInsToday: 10,
                upcomingClasses: const [],
                announcements: const [],
                leaderboard: const [],
              ),
            ),
            coachingTemplatesProvider.overrideWith((ref, id) async => const []),
          ],
        );
        expect(find.byKey(const Key('dossier_clear_medical_btn')), findsNothing);
        expect(find.textContaining('reservada a Dirección'), findsOneWidget);
        expect(find.textContaining('0 €'), findsNothing);
        await _cleanup(tester);

        // Non-staff MEMBER on B2bDashboardScreen NEVER subscribes to /staff STOMP
        final wsMember = _WsHarness();
        final memberOrg = _sampleOrg(myRole: 'MEMBER', myMembershipStatus: 'ACTIVE');
        await _pumpApp(
          tester,
          const B2bDashboardScreen(orgId: 2),
          logicalSize: const Size(1280, 960),
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            webSocketServiceProvider.overrideWith((ref) => wsMember.attach(ref)),
            b2bDashboardProvider.overrideWith((ref, id) async => _sampleB2bDashboard(org: memberOrg)),
            clubPlansProvider.overrideWith((ref) async => const []),
          ],
        );
        expect(wsMember.subscribedDestinations, isEmpty);
        await _cleanup(tester);
      },
    );

    testWidgets(
      'ClientDossierScreen allows creating first PT pack with 0 existing packs & preserves nested FLAG_SECURE ref-count',
      (tester) async {
        final fakeOrgRepo = _FakeV4OrgRepo();
        final ws = _WsHarness();
        final securityCalls = <bool>[];
        const securityChannel = MethodChannel(ScreenSecurityService.channelName);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(securityChannel, (call) async {
          if (call.method == ScreenSecurityService.methodSetScreenSecure) {
            final args = call.arguments as Map<dynamic, dynamic>;
            securityCalls.add(args['enabled'] == true);
          }
          return null;
        });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(securityChannel, null);
        });
        final securityService = ScreenSecurityService(isSupportedOverride: true);
        final ownerOrg = _sampleOrg(myRole: 'OWNER', myMembershipStatus: 'ACTIVE');
        const zeroPackDossier = ClientDossier(
          organizationId: 2,
          userId: 31,
          username: 'carlos_risk',
          displayName: 'Carlos Riesgo',
          membershipStatus: 'ACTIVE',
          ptCreditsRemaining: 0,
          activePtPacks: [],
        );

        await _pumpApp(
          tester,
          const B2bDashboardScreen(orgId: 2),
          logicalSize: const Size(600, 960),
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            screenSecurityServiceProvider.overrideWithValue(securityService),
            webSocketServiceProvider.overrideWith((ref) => ws.attach(ref)),
            organizationRepositoryProvider.overrideWithValue(fakeOrgRepo),
            b2bDashboardProvider.overrideWith((ref, id) async => _sampleB2bDashboard(org: ownerOrg)),
            clientDossierProvider.overrideWith((ref, p) async => zeroPackDossier),
            organizationDetailProvider.overrideWith(
              (ref, id) async => OrganizationDetail(
                organization: ownerOrg,
                occupancyPercent: 20,
                checkInsToday: 10,
                upcomingClasses: const [],
                announcements: const [],
                leaderboard: const [],
              ),
            ),
            coachingTemplatesProvider.overrideWith((ref, id) async => const []),
            clubPlansProvider.overrideWith((ref) async => const []),
          ],
        );

        expect(securityService.isSecured, isTrue);
        expect(securityCalls, [true]);

        // Push ClientDossierScreen on top of B2bDashboardScreen
        Navigator.of(tester.element(find.byType(B2bDashboardScreen))).push(
          MaterialPageRoute<void>(builder: (_) => const ClientDossierScreen(orgId: 2, userId: 31)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        // 0-pack ClientDossierScreen STILL exposes + Nuevo bono PT and creates first pack
        expect(find.byKey(const Key('dossier_pt_packs_section')), findsOneWidget);
        await _ensureAndTap(tester, find.text('+ Nuevo bono PT'));
        await _ensureAndTap(tester, find.text('Crear bono PT'));
        expect(fakeOrgRepo.createPtPackCalls, 1);
        expect(fakeOrgRepo.lastPtPackUserId, 31);

        // Pop ClientDossierScreen -> FLAG_SECURE MUST remain active because B2bDashboardScreen is still mounted!
        Navigator.of(tester.element(find.byType(ClientDossierScreen))).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(securityService.isSecured, isTrue);
        expect(securityCalls, [true]);

        // Dispose B2bDashboardScreen -> NOW FLAG_SECURE releases cleanly once
        await _cleanup(tester);
        expect(securityService.isSecured, isFalse);
        expect(securityCalls, [true, false]);
      },
    );

    testWidgets(
      'Playbook Editor updates rule, Announcement edit preserves expiresAt & validates DEPARTMENT, and PT Pack/WIN offer exclude staff & PENDING',
      (tester) async {
        final fakeRepo = _FakeV4OrgRepo();
        final ws = _WsHarness();
        final ownerOrg = _sampleOrg(myRole: 'OWNER', subscriptionTier: 'PRO');
        final mixedMembers = [
          OrganizationMemberItem.fromJson({
            'userId': 1,
            'username': 'ana_owner',
            'displayName': 'Ana Owner',
            'role': 'OWNER',
            'membershipStatus': 'ACTIVE',
            'churnRiskScore': 95,
          }),
          OrganizationMemberItem.fromJson({
            'userId': 32,
            'username': 'lucia_pending',
            'displayName': 'Lucía Pendiente',
            'role': 'MEMBER',
            'membershipStatus': 'PENDING',
            'churnRiskScore': 90,
          }),
          OrganizationMemberItem.fromJson({
            'userId': 31,
            'username': 'carlos_active',
            'displayName': 'Carlos Activo',
            'role': 'MEMBER',
            'membershipStatus': 'ACTIVE',
            'churnRiskLevel': 'HIGH',
            'churnRiskScore': 80,
          }),
        ];
        final expiringAnnouncement = ClubAnnouncement.fromJson({
          'id': 55,
          'title': 'Horario Navidad',
          'content': 'Abrimos hasta las 14:00.',
          'category': 'SCHEDULE',
          'priority': 'IMPORTANT',
          'audienceScope': 'ALL',
          'pinned': true,
          'expiresAt': DateTime.now().add(const Duration(days: 5)).toIso8601String(),
          'readCount': 12,
          'readRatePct': 50.0,
        });
        final dash = _sampleB2bDashboard(org: ownerOrg, members: mixedMembers);

        await _pumpApp(
          tester,
          const B2bDashboardScreen(orgId: 2),
          logicalSize: const Size(1280, 960),
          overrides: [
            currentUserIdProvider.overrideWithValue(999), // not user 1 so isSelf is false
            webSocketServiceProvider.overrideWith((ref) => ws.attach(ref)),
            organizationRepositoryProvider.overrideWithValue(fakeRepo),
            b2bDashboardProvider.overrideWith((ref, id) async => dash),
            organizationDetailProvider.overrideWith(
              (ref, id) async => OrganizationDetail(
                organization: ownerOrg,
                occupancyPercent: 30,
                checkInsToday: 38,
                upcomingClasses: const [],
                announcements: [expiringAnnouncement],
                leaderboard: const [],
              ),
            ),
            orgAnnouncementsProvider.overrideWith((ref, id) async => [expiringAnnouncement]),
            retentionSummaryProvider.overrideWith((ref, id) async => _sampleRetentionSummary()),
            retentionPlaybooksProvider
                .overrideWith((ref, id) async => _sampleRetentionSummary().playbooks),
            waiverComplianceProvider.overrideWith((ref, id) async => _sampleWaiverCompliance()),
            auditLogPageProvider.overrideWith((ref, p) async => _sampleAuditPage()),
            ptPacksProvider.overrideWith((ref, p) async => const []),
            ptRevenueForecastProvider.overrideWith((ref, id) async => _samplePtForecast()),
            coachingRosterProvider.overrideWith(
              (ref, p) async => CoachingRoster.fromJson({
                'totalClients': 1,
                'assignedClients': 1,
                'unassignedClients': 0,
                'highRiskClients': 1,
                'coaches': const [],
                'clients': const [],
              }),
            ),
            coachingAnalyticsProvider.overrideWith(
              (ref, id) async => CoachingAnalytics.fromJson({
                'totalClients': 1,
                'assignedClients': 1,
                'avgAdherencePct': 78.0,
                'avgRecovery': 80,
                'coaches': const [],
              }),
            ),
            coachingTemplatesProvider.overrideWith((ref, id) async => const []),
            clubPlansProvider.overrideWith((ref) async => const []),
          ],
        );

        // 1. Retención IA: WIN button hidden for OWNER (1) & PENDING (32), visible for ACTIVE MEMBER (31)
        await _ensureAndTap(tester, find.text('Retención IA'));
        expect(find.byKey(const Key('winback_offer_btn_1')), findsNothing);
        expect(find.byKey(const Key('winback_offer_btn_32')), findsNothing);
        expect(find.byKey(const Key('winback_offer_btn_31')), findsOneWidget);

        // Batch outreach filters out OWNER & PENDING, sending ONLY eligible active MEMBER [31]
        await _ensureAndTap(tester, find.byKey(const Key('retention_batch_outreach_btn')));
        await _ensureAndTap(tester, find.byKey(const Key('batch_outreach_submit_btn')));
        expect(fakeRepo.lastBatchUserIds, [31]);

        // Playbook Editor edits name, days, channel & template
        await _ensureAndTap(tester, find.byKey(const Key('retention_playbooks_btn')));
        await _ensureAndTap(tester, find.byKey(const Key('playbook_edit_INACTIVE_14D')));
        await tester.enterText(find.byKey(const Key('playbook_name_field')), 'Rescate VIP 21d');
        await tester.enterText(find.byKey(const Key('playbook_days_field')), '21');
        await _ensureAndTap(tester, find.byKey(const Key('playbook_channel_WINBACK_OFFER')));
        await tester.enterText(
          find.byKey(const Key('playbook_msg_field')),
          'Vuelve esta semana con 20% dto usando tu código WIN.',
        );
        await _ensureAndTap(tester, find.byKey(const Key('playbook_save_btn')));
        expect(fakeRepo.lastPlaybookTrigger, 'INACTIVE_14D');
        expect(fakeRepo.lastPlaybookName, 'Rescate VIP 21d');
        expect(fakeRepo.lastPlaybookDays, 21);
        expect(fakeRepo.lastPlaybookChannel, 'WINBACK_OFFER');
        Navigator.of(tester.element(find.byKey(const Key('playbook_toggle_INACTIVE_14D')))).pop();
        await tester.pump(const Duration(milliseconds: 300));

        // 2. Announcements v2 edit: preserves existing expiresAt & blocks empty DEPARTMENT
        await _ensureAndTap(tester, find.text('QR & Clases'));
        await _ensureAndTap(tester, find.byKey(const Key('ann_edit_btn_55')));
        expect(find.byKey(const Key('ann_expiry_keep')), findsOneWidget);
        await _ensureAndTap(tester, find.byKey(const Key('ann_audience_DEPARTMENT')));
        await _ensureAndTap(tester, find.byKey(const Key('ann_submit_btn')));
        expect(fakeRepo.updateAnnCalls, 0);
        expect(find.text('Indica el departamento destino'), findsOneWidget);

        await tester.enterText(find.byKey(const Key('ann_dept_field')), 'Ventas');
        await _ensureAndTap(tester, find.byKey(const Key('ann_submit_btn')));
        expect(fakeRepo.updateAnnCalls, 1);
        expect(fakeRepo.lastUpdatedAnnClearExpiresAt, isFalse);
        expect(fakeRepo.lastUpdatedAnnDept, 'Ventas');

        // 3. Create PT Pack filters out OWNER (1) & PENDING (32) and auto-selects ACTIVE MEMBER (31)
        await _ensureAndTap(tester, find.text('Coaching CRM'));
        await tester.pump(const Duration(milliseconds: 300));
        await _ensureAndTap(tester, find.byKey(const Key('new_pt_pack_btn')));
        expect(find.byKey(const Key('pt_pack_member_chip_1')), findsNothing);
        expect(find.byKey(const Key('pt_pack_member_chip_32')), findsNothing);
        expect(find.byKey(const Key('pt_pack_member_chip_31')), findsOneWidget);
        await _ensureAndTap(tester, find.byKey(const Key('pt_pack_create_submit_btn')));
        expect(fakeRepo.createPtPackCalls, 1);
        expect(fakeRepo.lastPtPackUserId, 31);

        await _cleanup(tester);
      },
    );

    testWidgets(
      'ClubHubScreen cancels stale cross-org waiver sheet on org switch & ReceptionKioskScreen surfaces roster error card',
      (tester) async {
        final fakeRepo = _FakeV4OrgRepo();
        final ws = _WsHarness();
        final waiverCompleter = Completer<WaiverTemplate>();
        fakeRepo.onGetCurrentWaiver = (_) => waiverCompleter.future;

        final org2 = _sampleOrg(
          id: 2,
          name: 'Club Dos',
          myRole: 'MEMBER',
          requireWaiverForAccess: true,
        );
        final org3 = _sampleOrg(
          id: 3,
          name: 'Club Tres',
          myRole: 'MEMBER',
          requireWaiverForAccess: false,
        );

        await _pumpApp(
          tester,
          const ClubHubScreen(),
          logicalSize: const Size(430, 932),
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            webSocketServiceProvider.overrideWith((ref) => ws.attach(ref)),
            organizationRepositoryProvider.overrideWithValue(fakeRepo),
            myOrganizationsProvider.overrideWith((ref) async => [org2, org3]),
            organizationDetailProvider.overrideWith(
              (ref, id) async => OrganizationDetail(
                organization: id == 2 ? org2 : org3,
                occupancyPercent: 25,
                checkInsToday: 12,
                upcomingClasses: const [],
                announcements: const [],
                leaderboard: const [],
              ),
            ),
            currentWaiverProvider.overrideWith((ref, id) async {
              if (id == 2) throw Exception('network hiccup');
              return _sampleWaiverTemplate(signed: true);
            }),
            myPtPacksProvider.overrideWith((ref, id) async => _sampleMyPtPacks()),
            orgChallengesProvider.overrideWith((ref, id) async => const []),
            orgDirectoryProvider.overrideWith((ref) async => const []),
            clubPlansProvider.overrideWith((ref) async => const []),
            myCoachingPlanProvider.overrideWith(
              (ref, id) async => MyCoachingPlan.fromJson({'hasAssignedCoach': false}),
            ),
          ],
        );

        await tester.pump(const Duration(milliseconds: 200));

        // Fallback waiver banner appears on org 2 when currentWaiverProvider errors
        expect(find.byKey(const Key('club_waiver_error_banner')), findsOneWidget);
        await tester.tap(find.text('Cargar'));
        await tester.pump();

        // User switches to Club Tres while org 2's getCurrentWaiver is still in-flight
        await tester.tap(find.widgetWithText(ChoiceChip, 'Club Tres'));
        await tester.pump(const Duration(milliseconds: 400));

        // Now complete org 2's waiver future -> org 2's sheet MUST NOT bleed onto Club Tres!
        waiverCompleter.complete(_sampleWaiverTemplate(signed: false));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byKey(const Key('waiver_submit_button')), findsNothing);
        await _cleanup(tester);

        // ReceptionKioskScreen surfaces roster error card when b2bDashboardProvider fails
        final staffOrg = _sampleOrg(myRole: 'OWNER', myMembershipStatus: 'ACTIVE');
        await _pumpApp(
          tester,
          const ReceptionKioskScreen(orgId: 2),
          logicalSize: const Size(1280, 900),
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            webSocketServiceProvider.overrideWith((ref) => ws.attach(ref)),
            organizationDetailProvider.overrideWith(
              (ref, id) async => OrganizationDetail(
                organization: staffOrg,
                occupancyPercent: 19,
                checkInsToday: 28,
                upcomingClasses: const [],
                announcements: const [],
                leaderboard: const [],
              ),
            ),
            b2bDashboardProvider.overrideWith((ref, id) async {
              throw Exception('Roster temporalmente no disponible');
            }),
          ],
        );
        expect(find.byKey(const Key('kiosk_roster_error_card')), findsOneWidget);
        await _cleanup(tester);
      },
    );
  });
}
