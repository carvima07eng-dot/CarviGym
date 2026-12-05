import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/coaching.dart';
import '../models/organization.dart';
import '../models/program.dart';
import '../models/routine.dart';
import 'api_client.dart';

final coachingRepositoryProvider =
    Provider((ref) => CoachingRepository(ref.read(dioProvider)));

List<Map<String, dynamic>> _parseMapList(Response<dynamic> res) =>
    expectJsonList(res.data, requestOptions: res.requestOptions)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

class CoachingRepository {
  final Dio _dio;
  CoachingRepository(this._dio);

  Future<CoachingRoster> getRoster(
    int orgId, {
    int? coachUserId,
    String? filter,
    String? search,
  }) async {
    final res = await _dio.get(
      '/organizations/$orgId/coaching/roster',
      queryParameters: {
        if (coachUserId != null) 'coachUserId': coachUserId,
        if (filter != null && filter.trim().isNotEmpty) 'filter': filter.trim(),
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    return CoachingRoster.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<OrganizationMemberItem> assignCoach(
    int orgId,
    int clientUserId, {
    int? coachUserId,
  }) async {
    final res = await _dio.put(
      '/organizations/$orgId/coaching/clients/$clientUserId/coach',
      data: {'coachUserId': coachUserId},
    );
    return OrganizationMemberItem.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<ClientDossier> getClientDossier(int orgId, int clientUserId) async {
    final res = await _dio.get('/organizations/$orgId/coaching/clients/$clientUserId');
    return ClientDossier.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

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
    final res = await _dio.put(
      '/organizations/$orgId/coaching/clients/$clientUserId/goals',
      data: {
        if (targetWorkoutsPerWeek != null) 'targetWorkoutsPerWeek': targetWorkoutsPerWeek,
        if (targetWeightKg != null) 'targetWeightKg': targetWeightKg,
        if (targetCalories != null) 'targetCalories': targetCalories,
        if (targetProteinG != null) 'targetProteinG': targetProteinG,
        if (bodyGoalSummary != null) 'bodyGoalSummary': bodyGoalSummary,
        if (goalTargetDate != null && goalTargetDate.isNotEmpty) 'goalTargetDate': goalTargetDate,
        if (clearFields != null && clearFields.isNotEmpty) 'clearFields': clearFields.toList(),
      },
    );
    return ClientDossier.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<List<CoachingNote>> getNotes(int orgId, {int? clientUserId}) async {
    final res = await _dio.get(
      '/organizations/$orgId/coaching/notes',
      queryParameters: clientUserId == null ? null : {'clientUserId': clientUserId},
    );
    return _parseMapList(res).map(CoachingNote.fromJson).toList();
  }

  Future<CoachingNote> createNote(
    int orgId, {
    required int clientUserId,
    String category = 'GENERAL',
    String visibility = 'STAFF_ONLY',
    required String content,
    bool pinned = false,
    int? relatedWorkoutId,
  }) async {
    final res = await _dio.post('/organizations/$orgId/coaching/notes', data: {
      'clientUserId': clientUserId,
      'category': category,
      'visibility': visibility,
      'content': content,
      'pinned': pinned,
      if (relatedWorkoutId != null) 'relatedWorkoutId': relatedWorkoutId,
    });
    return CoachingNote.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<CoachingNote> updateNote(
    int orgId,
    int noteId, {
    String? category,
    String? visibility,
    String? content,
    bool? pinned,
  }) async {
    final res = await _dio.put('/organizations/$orgId/coaching/notes/$noteId', data: {
      if (category != null) 'category': category,
      if (visibility != null) 'visibility': visibility,
      if (content != null) 'content': content,
      if (pinned != null) 'pinned': pinned,
    });
    return CoachingNote.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<void> deleteNote(int orgId, int noteId) =>
      _dio.delete('/organizations/$orgId/coaching/notes/$noteId');

  Future<CoachingNudge> sendNudge(
    int orgId,
    int clientUserId, {
    String nudgeType = 'CHECKIN',
    required String message,
  }) async {
    final res = await _dio.post(
      '/organizations/$orgId/coaching/clients/$clientUserId/nudge',
      data: {
        'nudgeType': nudgeType,
        'message': message,
      },
    );
    return CoachingNudge.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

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
    final res = await _dio.post(
      '/organizations/$orgId/coaching/clients/$clientUserId/assign-program',
      data: {
        'goal': goal.trim().toUpperCase(),
        if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
        if (description != null && description.trim().isNotEmpty)
          'description': description.trim(),
        'durationWeeks': durationWeeks,
        'daysPerWeek': daysPerWeek,
        if (experienceLevel != null && experienceLevel.trim().isNotEmpty)
          'experienceLevel': experienceLevel.trim(),
        'includeDeloadWeek': includeDeloadWeek,
        if (coachNote != null && coachNote.trim().isNotEmpty)
          'coachNote': coachNote.trim(),
      },
    );
    return TrainingProgram.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<List<Routine>> getTemplates(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/coaching/templates');
    return _parseMapList(res).map(Routine.fromJson).toList();
  }

  Future<Routine> createTemplate(int orgId, Map<String, dynamic> data) async {
    final res = await _dio.post('/organizations/$orgId/coaching/templates', data: data);
    return Routine.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<CoachingAnalytics> getAnalytics(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/coaching/analytics');
    return CoachingAnalytics.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<CoachSummary> updateCoachProfile(
    int orgId,
    int coachUserId, {
    String? coachSpecialty,
    int? coachingCapacity,
  }) async {
    final res = await _dio.put(
      '/organizations/$orgId/coaching/coaches/$coachUserId/profile',
      data: {
        if (coachSpecialty != null) 'coachSpecialty': coachSpecialty,
        if (coachingCapacity != null) 'coachingCapacity': coachingCapacity,
      },
    );
    return CoachSummary.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<MyCoachingPlan> getMyPlan(int orgId) async {
    final res = await _dio.get('/organizations/$orgId/coaching/my-plan');
    return MyCoachingPlan.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }
}
