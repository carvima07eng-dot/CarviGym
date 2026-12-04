import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/coaching.dart';
import '../models/routine.dart';
import '../repositories/coaching_repository.dart';
import 'auth_provider.dart';

typedef CoachingRosterParams = ({int orgId, int? coachUserId, String? filter, String? search});
typedef ClientDossierParams = ({int orgId, int clientUserId});
typedef CoachingNotesParams = ({int orgId, int? clientUserId});

final coachingRosterProvider =
    FutureProvider.autoDispose.family<CoachingRoster, CoachingRosterParams>((ref, p) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Completer<CoachingRoster>().future;
  return ref.read(coachingRepositoryProvider).getRoster(
        p.orgId,
        coachUserId: p.coachUserId,
        filter: p.filter,
        search: p.search,
      );
});

final clientDossierProvider =
    FutureProvider.autoDispose.family<ClientDossier, ClientDossierParams>((ref, p) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Completer<ClientDossier>().future;
  return ref.read(coachingRepositoryProvider).getClientDossier(p.orgId, p.clientUserId);
});

final coachingNotesProvider =
    FutureProvider.autoDispose.family<List<CoachingNote>, CoachingNotesParams>((ref, p) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(coachingRepositoryProvider).getNotes(p.orgId, clientUserId: p.clientUserId);
});

final coachingTemplatesProvider =
    FutureProvider.autoDispose.family<List<Routine>, int>((ref, orgId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(coachingRepositoryProvider).getTemplates(orgId);
});

final coachingAnalyticsProvider =
    FutureProvider.autoDispose.family<CoachingAnalytics, int>((ref, orgId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Completer<CoachingAnalytics>().future;
  return ref.read(coachingRepositoryProvider).getAnalytics(orgId);
});

final myCoachingPlanProvider =
    FutureProvider.autoDispose.family<MyCoachingPlan, int>((ref, orgId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Completer<MyCoachingPlan>().future;
  return ref.read(coachingRepositoryProvider).getMyPlan(orgId);
});
