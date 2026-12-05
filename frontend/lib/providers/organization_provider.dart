import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/theme.dart';
import '../models/gamification.dart';
import '../models/organization.dart';
import '../repositories/organization_repository.dart';
import 'auth_provider.dart';

/// Currently selected club/organization ID; automatically resets to null on logout or account switch.
final selectedOrganizationIdProvider = StateProvider<int?>((ref) {
  ref.watch(currentUserIdProvider);
  return null;
});

final myOrganizationsProvider = FutureProvider<List<OrganizationSummary>>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(organizationRepositoryProvider).getMyOrganizations();
});

final orgDirectoryProvider = FutureProvider<List<OrganizationSummary>>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(organizationRepositoryProvider).getDirectory();
});

/// Active club context (selected org or the user's primary club), null if none or logged out.
final activeOrganizationProvider = Provider<OrganizationSummary?>((ref) {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return null;
  final orgs = ref.watch(myOrganizationsProvider).valueOrNull;
  if (orgs == null || orgs.isEmpty) return null;
  final selectedId = ref.watch(selectedOrganizationIdProvider);
  if (selectedId != null) {
    for (final org in orgs) {
      if (org.id == selectedId) return org;
    }
  }
  return orgs.first;
});

/// Live white-label [BrandTheme] derived from the user's active club (falls back to default CarviGym).
final activeBrandProvider = Provider<BrandTheme>((ref) {
  final org = ref.watch(activeOrganizationProvider);
  if (org == null) return BrandTheme.defaultBrand;
  return BrandTheme.fromColors(
    primary: parseHexColor(org.brandColor, fallback: AppTheme.primary),
    secondary: parseHexColor(org.secondaryColor, fallback: AppTheme.accent),
    isWhiteLabeled: true,
    clubName: org.name,
    clubTagline: org.tagline,
    orgId: org.id,
  );
});

final clubPlansProvider = FutureProvider.autoDispose<List<SubscriptionPlan>>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(organizationRepositoryProvider).getPlans();
});

final organizationDetailProvider =
    FutureProvider.autoDispose.family<OrganizationDetail, int>((ref, orgId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) throw const UnauthenticatedException();
  return ref.read(organizationRepositoryProvider).getDetail(orgId);
});

final b2bDashboardProvider =
    FutureProvider.autoDispose.family<B2bDashboard, int>((ref, orgId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) throw const UnauthenticatedException();
  return ref.read(organizationRepositoryProvider).getB2bDashboard(orgId);
});

final wallboardProvider =
    FutureProvider.autoDispose.family<WallboardData, int>((ref, orgId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) throw const UnauthenticatedException();
  return ref.read(organizationRepositoryProvider).getWallboard(orgId);
});

final hrDashboardProvider =
    FutureProvider.autoDispose.family<HrDashboard, int>((ref, orgId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) throw const UnauthenticatedException();
  return ref.read(organizationRepositoryProvider).getHrDashboard(orgId);
});

final departmentLeaderboardProvider =
    FutureProvider.autoDispose.family<List<DepartmentStat>, int>((ref, orgId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(organizationRepositoryProvider).getDepartmentLeaderboard(orgId);
});

final orgChallengesProvider =
    FutureProvider.autoDispose.family<List<Challenge>, int>((ref, orgId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(organizationRepositoryProvider).getOrgChallenges(orgId);
});

final orgSitesProvider =
    FutureProvider.autoDispose.family<List<OrganizationSummary>, int>((ref, orgId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(organizationRepositoryProvider).getSites(orgId);
});

final orgQuotesProvider =
    FutureProvider.autoDispose.family<List<QuoteRequest>, int>((ref, orgId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(organizationRepositoryProvider).getQuotes(orgId);
});

typedef ClassRosterKey = (int orgId, int classId);

final classRosterProvider =
    FutureProvider.autoDispose.family<ClassRoster, ClassRosterKey>((ref, key) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) throw const UnauthenticatedException();
  return ref.read(organizationRepositoryProvider).getClassRoster(key.$1, key.$2);
});

// ------------------------------------------------------------------ WAVE 9D ENTERPRISE v4.0 PROVIDERS

final orgAnnouncementsProvider =
    FutureProvider.autoDispose.family<List<ClubAnnouncement>, int>((ref, orgId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(organizationRepositoryProvider).listAnnouncements(orgId);
});

final currentWaiverProvider =
    FutureProvider.autoDispose.family<WaiverTemplate, int>((ref, orgId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) throw const UnauthenticatedException();
  return ref.read(organizationRepositoryProvider).getCurrentWaiver(orgId);
});

final waiverComplianceProvider =
    FutureProvider.autoDispose.family<WaiverCompliance, int>((ref, orgId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) throw const UnauthenticatedException();
  return ref.read(organizationRepositoryProvider).getWaiverCompliance(orgId);
});

typedef PtPacksQueryParams = ({int orgId, int? userId});

final ptPacksProvider = FutureProvider.autoDispose
    .family<List<PtSessionPack>, PtPacksQueryParams>((ref, p) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(organizationRepositoryProvider).listPtPacks(p.orgId, userId: p.userId);
});

final myPtPacksProvider =
    FutureProvider.autoDispose.family<MyPtPacks, int>((ref, orgId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) throw const UnauthenticatedException();
  return ref.read(organizationRepositoryProvider).getMyPtPacks(orgId);
});

final ptRevenueForecastProvider =
    FutureProvider.autoDispose.family<PtRevenueForecast, int>((ref, orgId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) throw const UnauthenticatedException();
  return ref.read(organizationRepositoryProvider).getPtRevenueForecast(orgId);
});

typedef MemberCheckInKey = ({int orgId, int userId});

final memberCheckInAnalyticsProvider = FutureProvider.autoDispose
    .family<MemberCheckInAnalytics, MemberCheckInKey>((ref, k) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) throw const UnauthenticatedException();
  return ref
      .read(organizationRepositoryProvider)
      .getMemberCheckInAnalytics(k.orgId, k.userId);
});

final retentionSummaryProvider =
    FutureProvider.autoDispose.family<RetentionSummary, int>((ref, orgId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) throw const UnauthenticatedException();
  return ref.read(organizationRepositoryProvider).getRetentionSummary(orgId);
});

final retentionPlaybooksProvider =
    FutureProvider.autoDispose.family<List<RetentionPlaybook>, int>((ref, orgId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(organizationRepositoryProvider).listRetentionPlaybooks(orgId);
});

typedef AuditLogQueryParams = ({
  int orgId,
  String? action,
  int? actorUserId,
  int? days,
  int page,
  int size,
});

final auditLogPageProvider = FutureProvider.autoDispose
    .family<AuditLogPage, AuditLogQueryParams>((ref, p) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) throw const UnauthenticatedException();
  return ref.read(organizationRepositoryProvider).listAuditLogs(
        p.orgId,
        action: p.action,
        actorUserId: p.actorUserId,
        days: p.days,
        page: p.page,
        size: p.size,
      );
});
