import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../models/gamification.dart';
import '../models/organization.dart';
import '../models/routine.dart';
import 'api_client.dart';

final organizationRepositoryProvider =
    Provider((ref) => OrganizationRepository(ref.read(dioProvider)));

List<Map<String, dynamic>> _parseMapList(Response<dynamic> res) =>
    expectJsonList(res.data, requestOptions: res.requestOptions)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

DioException _captivePortalExportException(Response<String> res) => DioException(
      requestOptions: res.requestOptions,
      type: DioExceptionType.badResponse,
      response: Response<Map<String, dynamic>>(
        requestOptions: res.requestOptions,
        statusCode: res.statusCode ?? 200,
        data: const {'error': captivePortalErrorMessage},
      ),
      error: captivePortalErrorMessage,
      message: captivePortalErrorMessage,
    );

String _expectNonHtmlExport(Response<String> res) {
  final raw = res.data ?? '';
  final trimmed = raw.trimLeft().toLowerCase();
  if (trimmed.isEmpty ||
      trimmed.startsWith('<!doctype') ||
      trimmed.startsWith('<html') ||
      trimmed.startsWith('<head') ||
      trimmed.startsWith('<body') ||
      trimmed.startsWith('<script') ||
      trimmed.startsWith('<?xml')) {
    throw _captivePortalExportException(res);
  }
  return raw;
}

String _expectNonEmptyHtmlExport(Response<String> res) {
  final raw = res.data ?? '';
  if (raw.trim().isEmpty) {
    throw _captivePortalExportException(res);
  }
  return raw;
}

class OrganizationRepository {
  final Dio _dio;
  OrganizationRepository(this._dio);

  // ------------------------------------------------------------------ SaaS Plans & Quotes

  Future<List<SubscriptionPlan>> getPlans() async {
    final res = await _dio.get('/organizations/plans');
    return _parseMapList(res).map(SubscriptionPlan.fromJson).toList();
  }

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
    final res = await _dio.post('/organizations/quotes', data: {
      if (organizationId != null) 'organizationId': organizationId,
      'orgType': orgType,
      'requestedTier': requestedTier,
      'billingCycle': billingCycle,
      'estimatedSeats': estimatedSeats,
      'locationsCount': locationsCount,
      'companyName': companyName,
      'contactName': contactName,
      'contactEmail': contactEmail,
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
    });
    return QuoteRequest.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<List<QuoteRequest>> getQuotes(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/quotes');
    return _parseMapList(res).map(QuoteRequest.fromJson).toList();
  }

  // ------------------------------------------------------------------ Discovery, Creation & Joining

  Future<List<OrganizationSummary>> getMyOrganizations() async {
    final res = await _dio.get('/organizations/mine');
    return _parseMapList(res).map(OrganizationSummary.fromJson).toList();
  }

  Future<List<OrganizationSummary>> getDirectory() async {
    final res = await _dio.get('/organizations/directory');
    return _parseMapList(res).map(OrganizationSummary.fromJson).toList();
  }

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
    final res = await _dio.post('/organizations', data: {
      'name': name,
      'orgType': orgType,
      if (tagline != null && tagline.trim().isNotEmpty) 'tagline': tagline.trim(),
      if (description != null && description.isNotEmpty) 'description': description,
      if (city != null && city.isNotEmpty) 'city': city,
      if (address != null && address.isNotEmpty) 'address': address,
      if (siteLabel != null && siteLabel.trim().isNotEmpty) 'siteLabel': siteLabel.trim(),
      if (brandColor != null) 'brandColor': brandColor,
      if (secondaryColor != null) 'secondaryColor': secondaryColor,
      'subscriptionTier': subscriptionTier,
      if (billingCycle != null) 'billingCycle': billingCycle,
      if (billingEmail != null && billingEmail.trim().isNotEmpty)
        'billingEmail': billingEmail.trim(),
      if (defaultDepartments != null && defaultDepartments.trim().isNotEmpty)
        'defaultDepartments': defaultDepartments.trim(),
      'maxCapacity': maxCapacity,
      'monthlyFeeEur': monthlyFeeEur,
      if (isPublicDirectory != null) 'isPublicDirectory': isPublicDirectory,
      if (requireJoinApproval != null) 'requireJoinApproval': requireJoinApproval,
      if (seedStarterContent != null) 'seedStarterContent': seedStarterContent,
    });
    return OrganizationSummary.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<OrganizationSummary> createDemoSandbox({String type = 'GYM'}) async {
    final res = await _dio.post('/organizations/demo-sandbox', queryParameters: {'type': type});
    return OrganizationSummary.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<OrganizationSummary> joinByCode(String inviteCode, {String? department}) async {
    final res = await _dio.post('/organizations/join', data: {
      'inviteCode': inviteCode.trim(),
      if (department != null && department.trim().isNotEmpty) 'department': department.trim(),
    });
    return OrganizationSummary.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<OrganizationSummary> joinPublicOrganization(int orgId, {String? department}) async {
    final res = await _dio.post('/organizations/$orgId/join-public', data: {
      if (department != null && department.trim().isNotEmpty) 'department': department.trim(),
    });
    return OrganizationSummary.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  // ------------------------------------------------------------------ Detail, Dashboard & Wallboard

  Future<OrganizationDetail> getDetail(int orgId) async {
    final res = await _dio.get('/organizations/$orgId');
    return OrganizationDetail.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<B2bDashboard> getB2bDashboard(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/b2b-dashboard');
    return B2bDashboard.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<WallboardData> getWallboard(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/wallboard');
    return WallboardData.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  // ------------------------------------------------------------------ Kiosk Check-In & Check-Out

  Future<CheckInResult> checkIn(
    int orgId, {
    String? passCode,
    int? memberUserId,
    String? method,
  }) async {
    final res = await _dio.post('/organizations/$orgId/check-in', data: {
      if (passCode != null && passCode.isNotEmpty) 'passCode': passCode,
      if (memberUserId != null) 'memberUserId': memberUserId,
      if (method != null) 'method': method,
    });
    return CheckInResult.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  /// Staff-only audited check-in override when club requires digital waiver/PAR-Q+ before entry.
  Future<CheckInResult> checkInWithWaiverOverride(
    int orgId, {
    String? passCode,
    int? memberUserId,
    String? method,
    bool overrideWaiver = true,
  }) async {
    final res = await _dio.post('/organizations/$orgId/check-in', data: {
      if (passCode != null && passCode.isNotEmpty) 'passCode': passCode,
      if (memberUserId != null) 'memberUserId': memberUserId,
      if (method != null) 'method': method,
      'overrideWaiver': overrideWaiver,
    });
    return CheckInResult.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<CheckInResult> checkOut(
    int orgId, {
    String? passCode,
    int? memberUserId,
    String? method,
  }) async {
    final res = await _dio.post('/organizations/$orgId/check-out', data: {
      if (passCode != null && passCode.isNotEmpty) 'passCode': passCode,
      if (memberUserId != null) 'memberUserId': memberUserId,
      if (method != null) 'method': method,
    });
    return CheckInResult.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  // ------------------------------------------------------------------ Classes & Announcements v2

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
    final res = await _dio.post('/organizations/$orgId/classes', data: {
      'title': title,
      if (description != null && description.isNotEmpty) 'description': description,
      'category': category,
      'coachName': coachName,
      if (coachUserId != null) 'coachUserId': coachUserId,
      if (room != null && room.isNotEmpty) 'room': room,
      'startTime': startTime.toIso8601String(),
      'durationMinutes': durationMinutes,
      'capacity': capacity,
    });
    return GymClassItem.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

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
    final res = await _dio.post('/organizations/$orgId/classes/recurring', data: {
      'title': title.trim(),
      if (description != null && description.trim().isNotEmpty) 'description': description.trim(),
      'category': category.trim(),
      'coachName': coachName.trim(),
      if (coachUserId != null) 'coachUserId': coachUserId,
      if (room != null && room.trim().isNotEmpty) 'room': room.trim(),
      'capacity': capacity,
      'durationMinutes': durationMinutes,
      'startDate': startDate.trim(),
      'startTimeOfDay': startTimeOfDay.trim(),
      'daysOfWeek': daysOfWeek,
      'weeks': weeks,
    });
    return _parseMapList(res).map(GymClassItem.fromJson).toList();
  }

  Future<ClassRoster> getClassRoster(int orgId, int classId) async {
    final res = await _dio.get('/organizations/$orgId/classes/$classId/roster');
    return ClassRoster.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<ClassRoster> markClassAttendance(
    int orgId,
    int classId, {
    required int userId,
    required bool attended,
  }) async {
    final res = await _dio.put(
      '/organizations/$orgId/classes/$classId/attendance',
      data: {
        'userId': userId,
        'attended': attended,
      },
    );
    return ClassRoster.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<void> cancelClass(int orgId, int classId) =>
      _dio.delete('/organizations/$orgId/classes/$classId');

  Future<GymClassItem> bookClass(int orgId, int classId) async {
    final res = await _dio.post('/organizations/$orgId/classes/$classId/book');
    return GymClassItem.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<GymClassItem> cancelBooking(int orgId, int classId) async {
    final res = await _dio.delete('/organizations/$orgId/classes/$classId/book');
    return GymClassItem.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<List<ClubAnnouncement>> listAnnouncements(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/announcements');
    return _parseMapList(res).map(ClubAnnouncement.fromJson).toList();
  }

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
    final res = await _dio.post('/organizations/$orgId/announcements', data: {
      'title': title,
      'content': content,
      'category': category,
      'pinned': pinned,
      if (audienceScope != null && audienceScope.trim().isNotEmpty)
        'audienceScope': audienceScope.trim(),
      if (targetDepartment != null && targetDepartment.trim().isNotEmpty)
        'targetDepartment': targetDepartment.trim(),
      if (targetCoachUserId != null) 'targetCoachUserId': targetCoachUserId,
      if (priority != null && priority.trim().isNotEmpty) 'priority': priority.trim(),
      if (expiresAt != null) 'expiresAt': expiresAt.toIso8601String(),
    });
    return ClubAnnouncement.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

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
    final res = await _dio.put('/organizations/$orgId/announcements/$announcementId', data: {
      if (title != null) 'title': title,
      if (content != null) 'content': content,
      if (category != null) 'category': category,
      if (pinned != null) 'pinned': pinned,
      if (audienceScope != null) 'audienceScope': audienceScope,
      if (targetDepartment != null) 'targetDepartment': targetDepartment,
      if (targetCoachUserId != null) 'targetCoachUserId': targetCoachUserId,
      if (priority != null) 'priority': priority,
      if (expiresAt != null) 'expiresAt': expiresAt.toIso8601String(),
      if (clearExpiresAt != null) 'clearExpiresAt': clearExpiresAt,
    });
    return ClubAnnouncement.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<void> deleteAnnouncement(int orgId, int announcementId) =>
      _dio.delete('/organizations/$orgId/announcements/$announcementId');

  Future<ClubAnnouncement> markAnnouncementRead(int orgId, int announcementId) async {
    final res = await _dio.post('/organizations/$orgId/announcements/$announcementId/read');
    return ClubAnnouncement.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  // ------------------------------------------------------------------ Digital Waiver / PAR-Q+

  Future<WaiverTemplate> getCurrentWaiver(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/waiver/current');
    return WaiverTemplate.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<WaiverTemplate> updateWaiverTemplate(
    int orgId, {
    required String title,
    required String legalBody,
    bool requireParq = true,
    bool requireEmergencyContact = true,
    bool? requireWaiverForAccess,
  }) async {
    final res = await _dio.put('/organizations/$orgId/waiver/template', data: {
      'title': title.trim(),
      'legalBody': legalBody.trim(),
      'requireParq': requireParq,
      'requireEmergencyContact': requireEmergencyContact,
      if (requireWaiverForAccess != null) 'requireWaiverForAccess': requireWaiverForAccess,
    });
    return WaiverTemplate.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<WaiverAcceptance> acceptWaiver(
    int orgId, {
    required String signedFullName,
    Map<String, bool>? parqAnswers,
    String? emergencyContactName,
    String? emergencyContactPhone,
    String? emergencyContactRelation,
  }) async {
    final res = await _dio.post('/organizations/$orgId/waiver/accept', data: {
      'signedFullName': signedFullName.trim(),
      if (parqAnswers != null) 'parqAnswers': parqAnswers,
      if (emergencyContactName != null && emergencyContactName.trim().isNotEmpty)
        'emergencyContactName': emergencyContactName.trim(),
      if (emergencyContactPhone != null && emergencyContactPhone.trim().isNotEmpty)
        'emergencyContactPhone': emergencyContactPhone.trim(),
      if (emergencyContactRelation != null && emergencyContactRelation.trim().isNotEmpty)
        'emergencyContactRelation': emergencyContactRelation.trim(),
    });
    return WaiverAcceptance.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<WaiverCompliance> getWaiverCompliance(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/waiver/compliance');
    return WaiverCompliance.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<MemberWaiverStatus> updateMemberClearance(
    int orgId,
    int userId, {
    required String clearanceStatus,
    String? note,
  }) async {
    final res = await _dio.put('/organizations/$orgId/waiver/members/$userId/clearance', data: {
      'clearanceStatus': clearanceStatus,
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    });
    return MemberWaiverStatus.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  // ------------------------------------------------------------------ PT Session Packs & 90d Check-In Analytics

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
    final res = await _dio.post('/organizations/$orgId/pt-packs', data: {
      'userId': userId,
      if (coachUserId != null) 'coachUserId': coachUserId,
      'packName': packName.trim(),
      'totalCredits': totalCredits,
      'priceEur': priceEur,
      if (expiresAt != null && expiresAt.trim().isNotEmpty) 'expiresAt': expiresAt.trim(),
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
    });
    return PtSessionPack.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<List<PtSessionPack>> listPtPacks(int orgId, {int? userId}) async {
    final res = await _dio.get(
      '/organizations/$orgId/pt-packs',
      queryParameters: userId == null ? null : {'userId': userId},
    );
    return _parseMapList(res).map(PtSessionPack.fromJson).toList();
  }

  Future<MyPtPacks> getMyPtPacks(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/pt-packs/my');
    return MyPtPacks.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<PtSessionPack> consumePtCredits(
    int orgId,
    int packId, {
    int credits = 1,
    String? reason,
  }) async {
    final res = await _dio.post('/organizations/$orgId/pt-packs/$packId/consume', data: {
      'credits': credits,
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    });
    return PtSessionPack.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<PtSessionPack> adjustPtCredits(
    int orgId,
    int packId, {
    required int deltaCredits,
    required String reason,
  }) async {
    final res = await _dio.post('/organizations/$orgId/pt-packs/$packId/adjust', data: {
      'deltaCredits': deltaCredits,
      'reason': reason.trim(),
    });
    return PtSessionPack.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<PtRevenueForecast> getPtRevenueForecast(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/pt-packs/revenue-forecast');
    return PtRevenueForecast.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<MemberCheckInAnalytics> getMemberCheckInAnalytics(int orgId, int userId) async {
    final res = await _dio.get('/organizations/$orgId/members/$userId/check-in-analytics');
    return MemberCheckInAnalytics.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  // ------------------------------------------------------------------ Automated Retention & Win-Back Offers

  Future<RetentionSummary> getRetentionSummary(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/retention/summary');
    return RetentionSummary.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<RetentionIntervention> sendRetentionOffer(
    int orgId,
    int userId, {
    String offerType = 'FREE_PT_SESSION',
    String? offerLabel,
    required String message,
    int validDays = 14,
  }) async {
    final res = await _dio.post('/organizations/$orgId/retention/members/$userId/offer', data: {
      'offerType': offerType,
      if (offerLabel != null && offerLabel.trim().isNotEmpty) 'offerLabel': offerLabel.trim(),
      'message': message.trim(),
      'validDays': validDays,
    });
    return RetentionIntervention.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<BatchOutreachResult> sendBatchOutreach(
    int orgId, {
    List<int>? userIds,
    String offerType = 'FREE_PT_SESSION',
    String? offerLabel,
    required String message,
    int validDays = 14,
  }) async {
    final res = await _dio.post('/organizations/$orgId/retention/batch-outreach', data: {
      if (userIds != null && userIds.isNotEmpty) 'userIds': userIds,
      'offerType': offerType,
      if (offerLabel != null && offerLabel.trim().isNotEmpty) 'offerLabel': offerLabel.trim(),
      'message': message.trim(),
      'validDays': validDays,
    });
    return BatchOutreachResult.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<RetentionIntervention> redeemRetentionOffer(int orgId, String offerCode) async {
    final encoded = Uri.encodeComponent(offerCode.trim().toUpperCase());
    final res = await _dio.post('/organizations/$orgId/retention/offers/$encoded/redeem');
    return RetentionIntervention.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<List<RetentionPlaybook>> listRetentionPlaybooks(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/retention/playbooks');
    return _parseMapList(res).map(RetentionPlaybook.fromJson).toList();
  }

  Future<RetentionPlaybook> upsertRetentionPlaybook(
    int orgId,
    String triggerType, {
    required String name,
    int inactivityDays = 14,
    String channel = 'CHAT_NUDGE',
    required String messageTemplate,
    bool active = true,
  }) async {
    final encoded = Uri.encodeComponent(triggerType.trim());
    final res = await _dio.put('/organizations/$orgId/retention/playbooks/$encoded', data: {
      'name': name.trim(),
      'inactivityDays': inactivityDays,
      'channel': channel,
      'messageTemplate': messageTemplate.trim(),
      'active': active,
    });
    return RetentionPlaybook.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  // ------------------------------------------------------------------ Immutable Audit Logs

  Future<AuditLogPage> listAuditLogs(
    int orgId, {
    String? action,
    int? actorUserId,
    int? days,
    int page = 0,
    int size = 25,
  }) async {
    final res = await _dio.get(
      '/organizations/$orgId/audit-logs',
      queryParameters: {
        if (action != null && action.trim().isNotEmpty) 'action': action.trim(),
        if (actorUserId != null) 'actorUserId': actorUserId,
        if (days != null) 'days': days,
        'page': page,
        'size': size,
      },
    );
    return AuditLogPage.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<String> exportAuditLogs(
    int orgId, {
    String format = 'csv',
    String? action,
    int? days,
  }) async {
    final normalizedFormat = format.trim().toLowerCase();
    final res = await _dio.get<String>(
      '/organizations/$orgId/audit-logs/export',
      queryParameters: {
        'format': normalizedFormat,
        if (action != null && action.trim().isNotEmpty) 'action': action.trim(),
        if (days != null) 'days': days,
      },
      options: Options(responseType: ResponseType.plain),
    );
    if (normalizedFormat == 'json') {
      expectJsonList(res.data, requestOptions: res.requestOptions);
      return res.data!;
    }
    return _expectNonHtmlExport(res);
  }

  // ------------------------------------------------------------------ Members, RBAC & Ownership

  Future<OrganizationMemberItem> updateMyMembership(
    int orgId, {
    String? department,
    bool? shareWellnessAggregate,
    bool? shareWellnessWithCoach,
  }) async {
    final res = await _dio.put('/organizations/$orgId/my-membership', data: {
      if (department != null) 'department': department,
      if (shareWellnessAggregate != null) 'shareWellnessAggregate': shareWellnessAggregate,
      if (shareWellnessWithCoach != null) 'shareWellnessWithCoach': shareWellnessWithCoach,
    });
    return OrganizationMemberItem.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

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
    final res = await _dio.put('/organizations/$orgId/members/$memberUserId', data: {
      if (role != null) 'role': role,
      if (membershipStatus != null) 'membershipStatus': membershipStatus,
      if (planName != null) 'planName': planName,
      if (monthlyPriceEur != null) 'monthlyPriceEur': monthlyPriceEur,
      if (department != null) 'department': department,
      if (renewalDate != null && renewalDate.isNotEmpty) 'renewalDate': renewalDate,
    });
    return OrganizationMemberItem.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<void> removeMember(int orgId, int memberUserId) =>
      _dio.delete('/organizations/$orgId/members/$memberUserId');

  Future<OrganizationSummary> transferOwnership(int orgId, int newOwnerUserId) async {
    final res = await _dio.post('/organizations/$orgId/transfer-ownership', data: {
      'newOwnerUserId': newOwnerUserId,
    });
    return OrganizationSummary.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<void> sendOutreach(int orgId, int memberUserId, String message) =>
      _dio.post('/organizations/$orgId/members/$memberUserId/outreach',
          data: {'message': message});

  Future<Routine> assignRoutine(
    int orgId,
    int memberUserId,
    int routineId, {
    String? coachNote,
    int? targetDaysPerWeek,
    bool? notifyViaChat,
  }) async {
    final res = await _dio.post('/organizations/$orgId/members/$memberUserId/assign-routine', data: {
      'routineId': routineId,
      if (coachNote != null && coachNote.isNotEmpty) 'coachNote': coachNote,
      if (targetDaysPerWeek != null) 'targetDaysPerWeek': targetDaysPerWeek,
      if (notifyViaChat != null) 'notifyViaChat': notifyViaChat,
    });
    return Routine.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  // ------------------------------------------------------------------ Subscription, Trial, Logo & Multi-Site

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
    bool? requireWaiverForAccess,
    int? lateCancelHours,
  }) async {
    final res = await _dio.put('/organizations/$orgId/subscription', data: {
      if (subscriptionTier != null && subscriptionTier.trim().isNotEmpty)
        'subscriptionTier': subscriptionTier.trim(),
      if (billingCycle != null && billingCycle.trim().isNotEmpty)
        'billingCycle': billingCycle.trim(),
      if (billingEmail != null && billingEmail.trim().isNotEmpty)
        'billingEmail': billingEmail.trim(),
      if (tagline != null) 'tagline': tagline,
      if (brandColor != null && brandColor.trim().isNotEmpty) 'brandColor': brandColor.trim(),
      if (secondaryColor != null && secondaryColor.trim().isNotEmpty)
        'secondaryColor': secondaryColor.trim(),
      if (maxCapacity != null) 'maxCapacity': maxCapacity,
      if (monthlyFeeEur != null) 'monthlyFeeEur': monthlyFeeEur,
      if (description != null) 'description': description,
      if (defaultDepartments != null) 'defaultDepartments': defaultDepartments,
      if (isPublicDirectory != null) 'isPublicDirectory': isPublicDirectory,
      if (requireJoinApproval != null) 'requireJoinApproval': requireJoinApproval,
      if (allowSelfCheckIn != null) 'allowSelfCheckIn': allowSelfCheckIn,
      if (requireWaiverForAccess != null) 'requireWaiverForAccess': requireWaiverForAccess,
      if (lateCancelHours != null) 'lateCancelHours': lateCancelHours,
    });
    return OrganizationSummary.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<OrganizationSummary> startTrial(int orgId, String trialTier) async {
    final res = await _dio.post('/organizations/$orgId/subscription/start-trial', data: {
      'trialTier': trialTier,
    });
    return OrganizationSummary.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<OrganizationSummary> uploadLogo(int orgId, XFile file) async {
    final formData = FormData.fromMap({
      'file': await multipartImageFromXFile(file),
    });
    final res = await _dio.post('/organizations/$orgId/logo', data: formData);
    return OrganizationSummary.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<List<OrganizationSummary>> getSites(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/sites');
    return _parseMapList(res).map(OrganizationSummary.fromJson).toList();
  }

  Future<OrganizationSummary> createSite(
    int orgId, {
    required String name,
    required String siteLabel,
    String? city,
    String? address,
    int? maxCapacity,
    String? description,
  }) async {
    final res = await _dio.post('/organizations/$orgId/sites', data: {
      'name': name,
      'siteLabel': siteLabel,
      if (city != null && city.trim().isNotEmpty) 'city': city.trim(),
      if (address != null && address.trim().isNotEmpty) 'address': address.trim(),
      if (maxCapacity != null) 'maxCapacity': maxCapacity,
      if (description != null && description.trim().isNotEmpty) 'description': description.trim(),
    });
    return OrganizationSummary.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  // ------------------------------------------------------------------ Executive Exports

  Future<String> exportKpiCsv(int orgId) async {
    final res = await _dio.get<String>(
      '/organizations/$orgId/export/kpi.csv',
      options: Options(responseType: ResponseType.plain),
    );
    return _expectNonHtmlExport(res);
  }

  Future<String> exportExecutiveReportHtml(int orgId) async {
    final res = await _dio.get<String>(
      '/organizations/$orgId/export/executive-report.html',
      options: Options(responseType: ResponseType.plain),
    );
    return _expectNonEmptyHtmlExport(res);
  }

  Future<String> exportQrPosterHtml(int orgId) async {
    final res = await _dio.get<String>(
      '/organizations/$orgId/export/qr-poster.html',
      options: Options(responseType: ResponseType.plain),
    );
    return _expectNonEmptyHtmlExport(res);
  }

  // ------------------------------------------------------------------ Corporate Wellness, Departments & HR

  Future<List<DepartmentStat>> getDepartmentLeaderboard(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/departments/leaderboard');
    return _parseMapList(res).map(DepartmentStat.fromJson).toList();
  }

  Future<List<Challenge>> getOrgChallenges(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/challenges');
    return _parseMapList(res).map(Challenge.fromJson).toList();
  }

  Future<Challenge> createOrgChallenge(
    int orgId, {
    required String title,
    required String description,
    required String targetMetric,
    String teamMode = 'INDIVIDUAL',
    String? startDate,
    String? endDate,
    double? targetValue,
    int rewardXp = 150,
    bool autoEnrollActiveMembers = true,
  }) async {
    final res = await _dio.post('/organizations/$orgId/challenges', data: {
      'title': title,
      'description': description,
      'targetMetric': targetMetric,
      'teamMode': teamMode,
      if (startDate != null && startDate.isNotEmpty) 'startDate': startDate,
      if (endDate != null && endDate.isNotEmpty) 'endDate': endDate,
      if (targetValue != null) 'targetValue': targetValue,
      'rewardXp': rewardXp,
      'autoEnrollActiveMembers': autoEnrollActiveMembers,
    });
    return Challenge.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<List<DepartmentChallengeStanding>> getChallengeDepartmentLeaderboard(
    int orgId,
    int challengeId,
  ) async {
    final res = await _dio
        .get('/organizations/$orgId/challenges/$challengeId/department-leaderboard');
    return _parseMapList(res).map(DepartmentChallengeStanding.fromJson).toList();
  }

  Future<HrDashboard> getHrDashboard(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/hr-dashboard');
    return HrDashboard.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<HrDashboard> updateHrSettings(
    int orgId, {
    double? hrDailyAbsenteeismCostEur,
    double? hrBaselineAbsenteeismDays,
    String? defaultDepartments,
    bool? requireJoinApproval,
    String? tagline,
    String? billingEmail,
  }) async {
    final res = await _dio.put('/organizations/$orgId/hr-settings', data: {
      if (hrDailyAbsenteeismCostEur != null)
        'hrDailyAbsenteeismCostEur': hrDailyAbsenteeismCostEur,
      if (hrBaselineAbsenteeismDays != null)
        'hrBaselineAbsenteeismDays': hrBaselineAbsenteeismDays,
      if (defaultDepartments != null) 'defaultDepartments': defaultDepartments,
      if (requireJoinApproval != null) 'requireJoinApproval': requireJoinApproval,
      if (tagline != null) 'tagline': tagline,
      if (billingEmail != null && billingEmail.trim().isNotEmpty)
        'billingEmail': billingEmail.trim(),
    });
    return HrDashboard.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<String> exportHrReport(int orgId, {String format = 'csv'}) async {
    final normalizedFormat = format.trim().toLowerCase();
    final res = await _dio.get<String>(
      '/organizations/$orgId/hr-report/export',
      queryParameters: {'format': normalizedFormat},
      options: Options(responseType: ResponseType.plain),
    );
    if (normalizedFormat == 'json') {
      expectJsonMap(res.data, requestOptions: res.requestOptions);
      return res.data!;
    }
    return _expectNonHtmlExport(res);
  }

  Future<void> leaveOrganization(int orgId) => _dio.delete('/organizations/$orgId/leave');
}
