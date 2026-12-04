import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../models/gamification.dart';
import '../models/organization.dart';
import '../models/routine.dart';
import 'api_client.dart';

final organizationRepositoryProvider =
    Provider((ref) => OrganizationRepository(ref.read(dioProvider)));

Map<String, dynamic> _asMap(dynamic data) =>
    data is Map ? Map<String, dynamic>.from(data) : const <String, dynamic>{};

List<Map<String, dynamic>> _asMapList(dynamic data) => data is List
    ? data.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : const [];

class OrganizationRepository {
  final Dio _dio;
  OrganizationRepository(this._dio);

  // ------------------------------------------------------------------ SaaS Plans & Quotes

  Future<List<SubscriptionPlan>> getPlans() async {
    final res = await _dio.get('/organizations/plans');
    return _asMapList(res.data).map(SubscriptionPlan.fromJson).toList();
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
    return QuoteRequest.fromJson(_asMap(res.data));
  }

  Future<List<QuoteRequest>> getQuotes(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/quotes');
    return _asMapList(res.data).map(QuoteRequest.fromJson).toList();
  }

  // ------------------------------------------------------------------ Discovery, Creation & Joining

  Future<List<OrganizationSummary>> getMyOrganizations() async {
    final res = await _dio.get('/organizations/mine');
    return _asMapList(res.data).map(OrganizationSummary.fromJson).toList();
  }

  Future<List<OrganizationSummary>> getDirectory() async {
    final res = await _dio.get('/organizations/directory');
    return _asMapList(res.data).map(OrganizationSummary.fromJson).toList();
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
    return OrganizationSummary.fromJson(_asMap(res.data));
  }

  Future<OrganizationSummary> createDemoSandbox({String type = 'GYM'}) async {
    final res = await _dio.post('/organizations/demo-sandbox', queryParameters: {'type': type});
    return OrganizationSummary.fromJson(_asMap(res.data));
  }

  Future<OrganizationSummary> joinByCode(String inviteCode, {String? department}) async {
    final res = await _dio.post('/organizations/join', data: {
      'inviteCode': inviteCode.trim(),
      if (department != null && department.trim().isNotEmpty) 'department': department.trim(),
    });
    return OrganizationSummary.fromJson(_asMap(res.data));
  }

  Future<OrganizationSummary> joinPublicOrganization(int orgId, {String? department}) async {
    final res = await _dio.post('/organizations/$orgId/join-public', data: {
      if (department != null && department.trim().isNotEmpty) 'department': department.trim(),
    });
    return OrganizationSummary.fromJson(_asMap(res.data));
  }

  // ------------------------------------------------------------------ Detail, Dashboard & Wallboard

  Future<OrganizationDetail> getDetail(int orgId) async {
    final res = await _dio.get('/organizations/$orgId');
    return OrganizationDetail.fromJson(_asMap(res.data));
  }

  Future<B2bDashboard> getB2bDashboard(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/b2b-dashboard');
    return B2bDashboard.fromJson(_asMap(res.data));
  }

  Future<WallboardData> getWallboard(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/wallboard');
    return WallboardData.fromJson(_asMap(res.data));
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
    return CheckInResult.fromJson(_asMap(res.data));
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
    return CheckInResult.fromJson(_asMap(res.data));
  }

  // ------------------------------------------------------------------ Classes & Announcements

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
    return GymClassItem.fromJson(_asMap(res.data));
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
    return _asMapList(res.data).map(GymClassItem.fromJson).toList();
  }

  Future<ClassRoster> getClassRoster(int orgId, int classId) async {
    final res = await _dio.get('/organizations/$orgId/classes/$classId/roster');
    return ClassRoster.fromJson(_asMap(res.data));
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
    return ClassRoster.fromJson(_asMap(res.data));
  }

  Future<void> cancelClass(int orgId, int classId) =>
      _dio.delete('/organizations/$orgId/classes/$classId');

  Future<GymClassItem> bookClass(int orgId, int classId) async {
    final res = await _dio.post('/organizations/$orgId/classes/$classId/book');
    return GymClassItem.fromJson(_asMap(res.data));
  }

  Future<GymClassItem> cancelBooking(int orgId, int classId) async {
    final res = await _dio.delete('/organizations/$orgId/classes/$classId/book');
    return GymClassItem.fromJson(_asMap(res.data));
  }

  Future<ClubAnnouncement> createAnnouncement(
    int orgId, {
    required String title,
    required String content,
    String category = 'GENERAL',
    bool pinned = false,
  }) async {
    final res = await _dio.post('/organizations/$orgId/announcements', data: {
      'title': title,
      'content': content,
      'category': category,
      'pinned': pinned,
    });
    return ClubAnnouncement.fromJson(_asMap(res.data));
  }

  // ------------------------------------------------------------------ Members, RBAC & Ownership

  Future<OrganizationMemberItem> updateMyMembership(
    int orgId, {
    String? department,
    bool? shareWellnessAggregate,
  }) async {
    final res = await _dio.put('/organizations/$orgId/my-membership', data: {
      if (department != null) 'department': department,
      if (shareWellnessAggregate != null) 'shareWellnessAggregate': shareWellnessAggregate,
    });
    return OrganizationMemberItem.fromJson(_asMap(res.data));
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
    return OrganizationMemberItem.fromJson(_asMap(res.data));
  }

  Future<void> removeMember(int orgId, int memberUserId) =>
      _dio.delete('/organizations/$orgId/members/$memberUserId');

  Future<OrganizationSummary> transferOwnership(int orgId, int newOwnerUserId) async {
    final res = await _dio.post('/organizations/$orgId/transfer-ownership', data: {
      'newOwnerUserId': newOwnerUserId,
    });
    return OrganizationSummary.fromJson(_asMap(res.data));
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
    return Routine.fromJson(_asMap(res.data));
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
    });
    return OrganizationSummary.fromJson(_asMap(res.data));
  }

  Future<OrganizationSummary> startTrial(int orgId, String trialTier) async {
    final res = await _dio.post('/organizations/$orgId/subscription/start-trial', data: {
      'trialTier': trialTier,
    });
    return OrganizationSummary.fromJson(_asMap(res.data));
  }

  Future<OrganizationSummary> uploadLogo(int orgId, XFile file) async {
    final formData = FormData.fromMap({
      'file': await multipartImageFromXFile(file),
    });
    final res = await _dio.post('/organizations/$orgId/logo', data: formData);
    return OrganizationSummary.fromJson(_asMap(res.data));
  }

  Future<List<OrganizationSummary>> getSites(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/sites');
    return _asMapList(res.data).map(OrganizationSummary.fromJson).toList();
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
    return OrganizationSummary.fromJson(_asMap(res.data));
  }

  // ------------------------------------------------------------------ Executive Exports

  Future<String> exportKpiCsv(int orgId) async {
    final res = await _dio.get<String>(
      '/organizations/$orgId/export/kpi.csv',
      options: Options(responseType: ResponseType.plain),
    );
    return res.data ?? '';
  }

  Future<String> exportExecutiveReportHtml(int orgId) async {
    final res = await _dio.get<String>(
      '/organizations/$orgId/export/executive-report.html',
      options: Options(responseType: ResponseType.plain),
    );
    return res.data ?? '';
  }

  Future<String> exportQrPosterHtml(int orgId) async {
    final res = await _dio.get<String>(
      '/organizations/$orgId/export/qr-poster.html',
      options: Options(responseType: ResponseType.plain),
    );
    return res.data ?? '';
  }

  // ------------------------------------------------------------------ Corporate Wellness, Departments & HR

  Future<List<DepartmentStat>> getDepartmentLeaderboard(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/departments/leaderboard');
    return _asMapList(res.data).map(DepartmentStat.fromJson).toList();
  }

  Future<List<Challenge>> getOrgChallenges(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/challenges');
    return _asMapList(res.data).map(Challenge.fromJson).toList();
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
    return Challenge.fromJson(_asMap(res.data));
  }

  Future<List<DepartmentChallengeStanding>> getChallengeDepartmentLeaderboard(
    int orgId,
    int challengeId,
  ) async {
    final res = await _dio
        .get('/organizations/$orgId/challenges/$challengeId/department-leaderboard');
    return _asMapList(res.data).map(DepartmentChallengeStanding.fromJson).toList();
  }

  Future<HrDashboard> getHrDashboard(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/hr-dashboard');
    return HrDashboard.fromJson(_asMap(res.data));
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
    return HrDashboard.fromJson(_asMap(res.data));
  }

  Future<String> exportHrReport(int orgId, {String format = 'csv'}) async {
    final res = await _dio.get<String>(
      '/organizations/$orgId/hr-report/export',
      queryParameters: {'format': format},
      options: Options(responseType: ResponseType.plain),
    );
    return res.data ?? '';
  }

  Future<void> leaveOrganization(int orgId) => _dio.delete('/organizations/$orgId/leave');
}
