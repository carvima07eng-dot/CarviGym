import 'dart:async';
import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../../config/spanish_labels.dart';
import '../../config/theme.dart';
import '../../models/coaching.dart';
import '../../models/exercise.dart';
import '../../models/organization.dart';
import '../../models/routine.dart';
import '../../providers/auth_provider.dart';
import '../../providers/coaching_provider.dart';
import '../../providers/exercise_provider.dart';
import '../../providers/organization_provider.dart';
import '../../providers/routine_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/coaching_repository.dart';
import '../../repositories/organization_repository.dart';
import '../../services/report_exporter.dart';
import '../../services/screen_security_service.dart';
import '../../services/websocket_service.dart';
import '../../widgets/club/member_pass_sheet.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/ui/ui.dart';

part 'dashboard_branding.dart';
part 'corporate_hr_tab.dart';
part 'coaching_crm_tab.dart';
part 'member_management_sheets.dart';
part 'class_management_sheets.dart';
part 'club_content_sheets.dart';
part 'retention_sheets.dart';
part 'waiver_and_pack_sheets.dart';

const _kFallbackPlans = <SubscriptionPlan>[
  SubscriptionPlan(
    tier: 'STARTER',
    name: 'Starter',
    tagline: 'Hasta 100 socios · QR + Clases + Rutinas',
    monthlyPriceEur: 79,
    annualPriceEur: 790,
    annualSavingsPct: 17,
    maxMemberSeats: 100,
    maxStaffSeats: 3,
  ),
  SubscriptionPlan(
    tier: 'PRO',
    name: 'Pro',
    tagline: 'Hasta 500 socios · + Radar IA + Coaching CRM + Quiosco & TV',
    monthlyPriceEur: 249,
    annualPriceEur: 2490,
    annualSavingsPct: 17,
    maxMemberSeats: 500,
    maxStaffSeats: 15,
    recommended: true,
  ),
  SubscriptionPlan(
    tier: 'ENTERPRISE',
    name: 'Enterprise',
    tagline: 'Hasta 5.000 usuarios · Multi-Sede + RRHH RGPD + Marca Blanca',
    monthlyPriceEur: 599,
    annualPriceEur: 5990,
    annualSavingsPct: 17,
    maxMemberSeats: 5000,
    maxStaffSeats: 100,
  ),
];

typedef ReportExportRunner = Future<ExportSaveResult> Function({
  required String filename,
  required String content,
  required bool openInBrowser,
});

DateTime _addCalendarDays(DateTime date, int days) =>
    DateTime(date.year, date.month, date.day + days);

@visibleForTesting
List<DateTime> computeRecurringClassSlots({
  required DateTime startDate,
  required int weeks,
  required Set<int> weekdays,
  required int hour,
  required int minute,
}) {
  final slots = <DateTime>[];
  final spanDays = weeks * 7;
  for (var offset = 0; offset < spanDays; offset++) {
    final d = _addCalendarDays(startDate, offset);
    if (weekdays.contains(d.weekday)) {
      slots.add(DateTime(d.year, d.month, d.day, hour, minute));
    }
  }
  return slots;
}

int _tierRank(String? tier) => switch (tier?.toUpperCase()) {
      'ENTERPRISE' => 2,
      'PRO' => 1,
      _ => 0,
    };

bool _canEditMember(OrganizationSummary org, OrganizationMemberItem target, bool isSelf) {
  if (isSelf || !org.isAdmin) return false;
  if (target.role == 'OWNER') return false;
  if (org.myRole == 'ADMIN' && target.role == 'ADMIN') return false;
  return true;
}

class B2bDashboardScreen extends ConsumerStatefulWidget {
  final int orgId;
  @visibleForTesting
  final ReportExportRunner? exportRunner;

  const B2bDashboardScreen({
    super.key,
    required this.orgId,
    this.exportRunner,
  });

  @override
  ConsumerState<B2bDashboardScreen> createState() => _B2bDashboardScreenState();
}

class _B2bDashboardScreenState extends ConsumerState<B2bDashboardScreen> {
  final _qrInputCtrl = TextEditingController();
  final _retentionSearchCtrl = TextEditingController();
  final _opsSearchCtrl = TextEditingController();

  CheckInResult? _lastCheckIn;
  bool _busy = false;
  String _retentionSearch = '';
  String _retentionFilter = 'ALL'; // ALL | PENDING | AT_RISK | HIGH_CRIT | ACTIVE | EXPIRED
  String _opsSearch = '';
  bool _annualBilling = false;
  bool _billingCycleInitialized = false;
  int _touchedPieIndex = -1;

  // Wave 9D Operations filters (Waiver compliance & Audit log viewer)
  String _waiverFilter = 'ALL'; // ALL | UNSIGNED | MEDICAL | SIGNED
  String? _auditActionFilter;
  int? _auditActorUserId;
  int _auditPage = 0;
  bool _exportingAudit = false;

  // Android FLAG_SECURE privacy shield (protects member PII, PAR-Q+ & revenue)
  Future<void> Function()? _releaseScreenSecurity;
  bool _disposed = false;

  // Staff-only STOMP live channel (/topic/org/{orgId}/staff — gated on confirmed staff role)
  int? _subscribedStaffOrgId;
  int? _desiredStaffOrgId;
  bool _staffStompScheduled = false;
  VoidCallback? _unsubStaff;
  StreamSubscription<void>? _reconnectSub;
  Timer? _stompDebounce;

  @override
  void initState() {
    super.initState();
    _acquireScreenSecurity();
    final ws = ref.read(webSocketServiceProvider);
    _reconnectSub = ws.onReconnect.listen((_) {
      if (!mounted || _subscribedStaffOrgId == null) return;
      _invalidateAllOrgProviders();
    });
  }

  Future<void> _acquireScreenSecurity() async {
    try {
      final release = await ref.read(screenSecurityServiceProvider).acquire();
      if (_disposed) {
        await release();
      } else {
        _releaseScreenSecurity = release;
      }
    } catch (_) {
      // Ignore platform channels unavailable in unit/widget tests or desktop.
    }
  }

  void _scheduleStaffSubscription(int? orgId) {
    _desiredStaffOrgId = orgId;
    if (_staffStompScheduled) return;
    _staffStompScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _staffStompScheduled = false;
      if (!mounted) return;
      _syncStaffSubscription(_desiredStaffOrgId);
    });
  }

  void _syncStaffSubscription(int? orgId) {
    if (orgId == _subscribedStaffOrgId) return;
    _stompDebounce?.cancel();
    _unsubStaff?.call();
    _unsubStaff = null;
    _subscribedStaffOrgId = orgId;
    if (orgId == null) return;
    final ws = ref.read(webSocketServiceProvider);
    _unsubStaff = ws.subscribe('/topic/org/$orgId/staff', (_) {
      if (!mounted) return;
      _stompDebounce?.cancel();
      _stompDebounce = Timer(const Duration(milliseconds: 500), () {
        if (!mounted || _subscribedStaffOrgId != orgId) return;
        _invalidateAllOrgProviders();
      });
    });
  }

  @override
  void didUpdateWidget(covariant B2bDashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orgId != widget.orgId) {
      _billingCycleInitialized = false;
      _auditActionFilter = null;
      _auditActorUserId = null;
      _auditPage = 0;
      _desiredStaffOrgId = null;
      _syncStaffSubscription(null);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _stompDebounce?.cancel();
    _reconnectSub?.cancel();
    _reconnectSub = null;
    _unsubStaff?.call();
    _unsubStaff = null;
    _subscribedStaffOrgId = null;
    final release = _releaseScreenSecurity;
    _releaseScreenSecurity = null;
    if (release != null) {
      release().catchError((_) {});
    }
    _qrInputCtrl.dispose();
    _retentionSearchCtrl.dispose();
    _opsSearchCtrl.dispose();
    super.dispose();
  }

  void _invalidateAllOrgProviders() {
    if (!mounted) return;
    ref.invalidate(b2bDashboardProvider(widget.orgId));
    ref.invalidate(organizationDetailProvider(widget.orgId));
    ref.invalidate(orgAnnouncementsProvider(widget.orgId));
    ref.invalidate(currentWaiverProvider(widget.orgId));
    ref.invalidate(waiverComplianceProvider(widget.orgId));
    ref.invalidate(retentionSummaryProvider(widget.orgId));
    ref.invalidate(retentionPlaybooksProvider(widget.orgId));
    ref.invalidate(ptPacksProvider);
    ref.invalidate(ptRevenueForecastProvider(widget.orgId));
    ref.invalidate(auditLogPageProvider);
    ref.invalidate(myOrganizationsProvider);
    ref.invalidate(wallboardProvider(widget.orgId));
    ref.invalidate(hrDashboardProvider(widget.orgId));
    ref.invalidate(departmentLeaderboardProvider(widget.orgId));
    ref.invalidate(orgSitesProvider(widget.orgId));
    ref.invalidate(orgQuotesProvider(widget.orgId));
    ref.invalidate(orgChallengesProvider(widget.orgId));
    ref.invalidate(coachingAnalyticsProvider(widget.orgId));
    ref.invalidate(coachingTemplatesProvider(widget.orgId));
    ref.invalidate(coachingRosterProvider);
    ref.invalidate(clientDossierProvider);
    ref.invalidate(coachingNotesProvider);
    ref.invalidate(myCoachingPlanProvider(widget.orgId));
  }

  Future<void> _refresh() async {
    try {
      _invalidateAllOrgProviders();
      await ref.read(b2bDashboardProvider(widget.orgId).future).then<void>((_) {}, onError: (_) {});
    } catch (_) {
      // Never allow RefreshIndicator.onRefresh to throw uncaught exceptions.
    }
  }

  void _handleError(BuildContext tabCtx, Object error) {
    final upgrade = parsePlanUpgradeError(error);
    if (upgrade != null) {
      showPlanUpgradeDialog(
        tabCtx,
        upgrade,
        onUpgradeTap: () {
          final ctrl = DefaultTabController.maybeOf(tabCtx);
          if (ctrl != null && ctrl.length >= 4) ctrl.animateTo(3);
        },
      );
      return;
    }
    showBrandedSnackBar(tabCtx, apiErrorMessage(error), backgroundColor: AppTheme.error);
  }

  Future<void> _validateQrPass({
    required BuildContext tabCtx,
    String? passCode,
    int? memberUserId,
    bool isCheckOut = false,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final repo = ref.read(organizationRepositoryProvider);
      final res = isCheckOut
          ? await repo.checkOut(
              widget.orgId,
              passCode: passCode,
              memberUserId: memberUserId,
              method: passCode != null ? 'QR' : 'MANUAL',
            )
          : await repo.checkIn(
              widget.orgId,
              passCode: passCode,
              memberUserId: memberUserId,
              method: passCode != null ? 'QR' : 'MANUAL',
            );
      if (!mounted) return;
      setState(() => _lastCheckIn = res);
      _qrInputCtrl.clear();
      _invalidateAllOrgProviders();
      if (res.accessGranted) AppTheme.celebrate();
      showBrandedSnackBar(
        context,
        res.message,
        backgroundColor: res.accessGranted
            ? (res.isCheckOut ? AppTheme.accent : AppTheme.success)
            : AppTheme.error,
      );
    } catch (e) {
      if (!mounted || !tabCtx.mounted) return;
      _handleError(tabCtx, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _approvePendingMember(BuildContext tabCtx, OrganizationMemberItem member) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(organizationRepositoryProvider).updateMember(
            widget.orgId,
            member.userId,
            membershipStatus: 'ACTIVE',
          );
      if (!mounted) return;
      _invalidateAllOrgProviders();
      AppTheme.celebrate();
      showBrandedSnackBar(
        context,
        '${member.displayName} aprobado y activo',
        backgroundColor: AppTheme.success,
      );
    } catch (e) {
      if (!mounted || !tabCtx.mounted) return;
      _handleError(tabCtx, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openOutreachDialog(OrganizationMemberItem member, BrandTheme brand) async {
    final sent = await showObsidianSheet<bool>(
      context: context,
      scopedBrand: brand,
      builder: (_) => _OutreachSheet(orgId: widget.orgId, member: member),
    );
    if (sent == true && mounted) {
      _invalidateAllOrgProviders();
      AppTheme.celebrate();
      showBrandedSnackBar(
        context,
        'Seguimiento enviado por chat a ${member.displayName}',
        backgroundColor: AppTheme.success,
      );
    }
  }

  Future<void> _openWinBackOfferSheet(
    BuildContext tabCtx,
    OrganizationMemberItem member,
    BrandTheme brand,
  ) async {
    final intervention = await showObsidianSheet<RetentionIntervention>(
      context: tabCtx,
      scopedBrand: brand,
      builder: (_) => _SendWinBackOfferSheet(
        orgId: widget.orgId,
        member: member,
        onPlanUpgradeRequired: (info) => showPlanUpgradeDialog(
          tabCtx,
          info,
          onUpgradeTap: () => DefaultTabController.maybeOf(tabCtx)?.animateTo(3),
        ),
      ),
    );
    if (intervention != null && mounted) {
      _invalidateAllOrgProviders();
      AppTheme.celebrate();
      final code = intervention.offerCode ?? 'WIN';
      showBrandedSnackBar(
        context,
        'Oferta $code enviada a ${member.displayName}',
        backgroundColor: AppTheme.success,
        duration: const Duration(seconds: 4),
      );
    }
  }

  Future<void> _openRetentionPlaybooksSheet(
    BuildContext tabCtx,
    BrandTheme brand, {
    required bool canEdit,
  }) async {
    await showObsidianSheet<void>(
      context: tabCtx,
      scopedBrand: brand,
      builder: (_) => _RetentionPlaybooksSheet(
        orgId: widget.orgId,
        canEdit: canEdit,
        onPlanUpgradeRequired: (info) => showPlanUpgradeDialog(
          tabCtx,
          info,
          onUpgradeTap: () => DefaultTabController.maybeOf(tabCtx)?.animateTo(3),
        ),
      ),
    );
    if (mounted) {
      ref.invalidate(retentionPlaybooksProvider(widget.orgId));
      ref.invalidate(retentionSummaryProvider(widget.orgId));
    }
  }

  Future<void> _openBatchOutreachSheet(
    BuildContext tabCtx,
    List<OrganizationMemberItem> members,
    BrandTheme brand,
  ) async {
    final res = await showObsidianSheet<BatchOutreachResult>(
      context: tabCtx,
      scopedBrand: brand,
      builder: (_) => _BatchOutreachSheet(
        orgId: widget.orgId,
        members: members,
        onPlanUpgradeRequired: (info) => showPlanUpgradeDialog(
          tabCtx,
          info,
          onUpgradeTap: () => DefaultTabController.maybeOf(tabCtx)?.animateTo(3),
        ),
      ),
    );
    if (res != null && mounted) {
      _invalidateAllOrgProviders();
      AppTheme.celebrate();
      final skipped = res.skippedCooldownCount + res.skippedIneligibleCount;
      showBrandedSnackBar(
        context,
        'Campaña lote completada: ${res.sentCount} ofertas enviadas ($skipped omitidos)',
        backgroundColor: AppTheme.success,
        duration: const Duration(seconds: 4),
      );
    }
  }

  Future<void> _openWaiverTemplateEditor(BuildContext tabCtx, BrandTheme brand) async {
    final current = ref.read(currentWaiverProvider(widget.orgId)).valueOrNull;
    final updated = await showObsidianSheet<WaiverTemplate>(
      context: tabCtx,
      scopedBrand: brand,
      builder: (_) => _WaiverTemplateEditorSheet(
        orgId: widget.orgId,
        initial: current,
      ),
    );
    if (updated != null && mounted) {
      _invalidateAllOrgProviders();
      AppTheme.celebrate();
      showBrandedSnackBar(
        context,
        'Plantilla Waiver v${updated.versionNumber} publicada',
        backgroundColor: AppTheme.success,
      );
    }
  }

  Future<void> _clearMedicalHold(BuildContext tabCtx, MemberWaiverStatus member) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(organizationRepositoryProvider).updateMemberClearance(
            widget.orgId,
            member.userId,
            clearanceStatus: 'CLEARED',
            note: 'Aptitud médica aprobada por el equipo del club',
          );
      if (!mounted) return;
      _invalidateAllOrgProviders();
      AppTheme.celebrate();
      showBrandedSnackBar(
        context,
        'Aptitud médica aprobada para ${member.displayName}',
        backgroundColor: AppTheme.success,
      );
    } catch (e) {
      if (!mounted || !tabCtx.mounted) return;
      _handleError(tabCtx, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleAnnouncementPin(BuildContext tabCtx, ClubAnnouncement ann) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(organizationRepositoryProvider).updateAnnouncement(
            widget.orgId,
            ann.id,
            pinned: !ann.pinned,
          );
      if (!mounted) return;
      ref.invalidate(orgAnnouncementsProvider(widget.orgId));
      ref.invalidate(organizationDetailProvider(widget.orgId));
      ref.invalidate(wallboardProvider(widget.orgId));
      showBrandedSnackBar(
        context,
        !ann.pinned ? 'Aviso fijado en portada y Wallboard' : 'Aviso desfijado',
      );
    } catch (e) {
      if (!mounted || !tabCtx.mounted) return;
      _handleError(tabCtx, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteAnnouncement(BuildContext tabCtx, ClubAnnouncement ann) async {
    final ok = await showObsidianConfirmDialog(
      context: tabCtx,
      title: '¿Eliminar "${ann.title}"?',
      message: 'El aviso dejará de mostrarse en el tablón de socios y en el TV Wallboard.',
      confirmLabel: 'Eliminar',
      cancelLabel: 'Cancelar',
      icon: Icons.delete_outline_rounded,
      destructive: true,
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(organizationRepositoryProvider).deleteAnnouncement(widget.orgId, ann.id);
      if (!mounted) return;
      ref.invalidate(orgAnnouncementsProvider(widget.orgId));
      ref.invalidate(organizationDetailProvider(widget.orgId));
      ref.invalidate(wallboardProvider(widget.orgId));
      showBrandedSnackBar(context, 'Aviso "${ann.title}" eliminado');
    } catch (e) {
      if (!mounted || !tabCtx.mounted) return;
      _handleError(tabCtx, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportAuditLogs(
    BuildContext tabCtx,
    OrganizationSummary org,
    BrandTheme brand, {
    required String format,
  }) async {
    if (_exportingAudit) return;
    setState(() => _exportingAudit = true);
    try {
      final content = await ref.read(organizationRepositoryProvider).exportAuditLogs(
            widget.orgId,
            format: format,
            action: _auditActionFilter,
          );
      if (!mounted) return;
      final slug = org.slug.isNotEmpty ? org.slug : 'club-${org.id}';
      final runner = widget.exportRunner ?? ReportExporter.saveAndOpenReport;
      final res = await runner(
        filename: '$slug-audit-log.$format',
        content: content,
        openInBrowser: false,
      );
      if (!mounted) return;
      if (res.savedPath != null) {
        AppTheme.celebrate();
        showBrandedSnackBar(
          context,
          'Registro de auditoría guardado en ${res.savedPath}',
          backgroundColor: AppTheme.success,
          duration: const Duration(seconds: 4),
        );
      } else {
        await showExportPreviewSheet(
          context,
          title: 'Registro de Auditoría (${format.toUpperCase()}) · ${org.name}',
          content: content,
          copiedSnackMessage: 'Registro de auditoría copiado al portapapeles',
          scopedBrand: brand,
        );
      }
    } catch (e) {
      if (!mounted || !tabCtx.mounted) return;
      _handleError(tabCtx, e);
    } finally {
      if (mounted) setState(() => _exportingAudit = false);
    }
  }

  Future<void> _openAssignRoutineSheet(OrganizationMemberItem member, BrandTheme brand) async {
    final assigned = await showObsidianSheet<Routine>(
      context: context,
      scopedBrand: brand,
      builder: (_) => _AssignRoutineSheet(
        orgId: widget.orgId,
        memberUserId: member.userId,
        memberName: member.displayName,
      ),
    );
    if (assigned != null && mounted) {
      _invalidateAllOrgProviders();
      AppTheme.celebrate();
      showBrandedSnackBar(
        context,
        'Rutina "${assigned.name}" asignada a ${member.displayName}',
        backgroundColor: AppTheme.success,
      );
    }
  }

  Future<void> _openMemberManageSheet(
    OrganizationSummary org,
    OrganizationMemberItem member,
    BrandTheme brand,
  ) async {
    final changed = await showObsidianSheet<String>(
      context: context,
      scopedBrand: brand,
      builder: (_) => _MemberManageSheet(org: org, member: member),
    );
    if (changed != null && mounted) {
      _invalidateAllOrgProviders();
      showBrandedSnackBar(context, changed, backgroundColor: AppTheme.success);
    }
  }

  Future<void> _openCreateClassSheet(BrandTheme brand) async {
    final result = await showObsidianSheet<({bool isRecurring, String title, int count})>(
      context: context,
      scopedBrand: brand,
      builder: (_) => _CreateClassSheet(orgId: widget.orgId),
    );
    if (result != null && mounted) {
      _invalidateAllOrgProviders();
      AppTheme.celebrate();
      final msg = result.isRecurring
          ? 'Se han programado ${result.count} clases recurrentes'
          : 'Clase "${result.title}" publicada en el horario del club';
      showBrandedSnackBar(
        context,
        msg,
        backgroundColor: AppTheme.success,
      );
    }
  }

  Future<void> _openClassRosterSheet(GymClassItem cls, BrandTheme brand) async {
    await showObsidianSheet<void>(
      context: context,
      scopedBrand: brand,
      builder: (_) => _ClassAttendanceRosterSheet(
        orgId: widget.orgId,
        gymClass: cls,
        brand: brand,
      ),
    );
  }

  Future<void> _openAnnouncementSheet(BrandTheme brand, {ClubAnnouncement? existing}) async {
    final saved = await showObsidianSheet<bool>(
      context: context,
      scopedBrand: brand,
      builder: (_) => _AnnouncementSheet(orgId: widget.orgId, existing: existing),
    );
    if (saved == true && mounted) {
      ref.invalidate(orgAnnouncementsProvider(widget.orgId));
      ref.invalidate(organizationDetailProvider(widget.orgId));
      ref.invalidate(wallboardProvider(widget.orgId));
      showBrandedSnackBar(
        context,
        existing != null
            ? 'Anuncio actualizado'
            : 'Anuncio publicado en el tablón y TV Wallboard',
        backgroundColor: AppTheme.success,
      );
    }
  }

  Future<void> _confirmCancelClass(GymClassItem cls) async {
    final ok = await showObsidianConfirmDialog(
      context: context,
      title: '¿Cancelar "${cls.title}"?',
      message: 'Esta clase desaparecerá del horario visible para los socios.',
      confirmLabel: 'Cancelar clase',
      cancelLabel: 'Volver',
      icon: Icons.event_busy_rounded,
      destructive: true,
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(organizationRepositoryProvider).cancelClass(widget.orgId, cls.id);
      if (!mounted) return;
      ref.invalidate(organizationDetailProvider(widget.orgId));
      ref.invalidate(wallboardProvider(widget.orgId));
      showBrandedSnackBar(context, 'Clase "${cls.title}" cancelada');
    } catch (e) {
      if (!mounted) return;
      showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _updateTier(BuildContext tabCtx, String tier) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(organizationRepositoryProvider).updateSubscription(
            widget.orgId,
            subscriptionTier: tier,
            billingCycle: _annualBilling ? 'ANNUAL' : 'MONTHLY',
          );
      if (!mounted) return;
      await _refresh();
      if (!mounted) return;
      AppTheme.celebrate();
      showBrandedSnackBar(
        context,
        'Plan actualizado a CarviGym ${SpanishLabels.subscriptionTierLabel(tier)} (${_annualBilling ? 'Anual' : 'Mensual'})',
        backgroundColor: AppTheme.success,
      );
    } catch (e) {
      if (!mounted || !tabCtx.mounted) return;
      _handleError(tabCtx, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startTrial(BuildContext tabCtx, String trialTier) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(organizationRepositoryProvider).startTrial(widget.orgId, trialTier);
      if (!mounted) return;
      await _refresh();
      if (!mounted) return;
      AppTheme.celebrate();
      showBrandedSnackBar(
        context,
        'Prueba gratuita de 14 días de ${SpanishLabels.subscriptionTierLabel(trialTier)} activada',
        backgroundColor: AppTheme.success,
      );
    } catch (e) {
      if (!mounted || !tabCtx.mounted) return;
      _handleError(tabCtx, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openExportSheet(
    BuildContext tabCtx,
    B2bDashboard dash,
    BrandTheme brand,
  ) async {
    final outcome = await showObsidianSheet<_ExportSheetOutcome>(
      context: tabCtx,
      scopedBrand: brand,
      builder: (_) => _ExportReportSheet(
        orgId: widget.orgId,
        dash: dash,
        exportRunner: widget.exportRunner ?? ReportExporter.saveAndOpenReport,
      ),
    );
    if (outcome == null || !mounted || !tabCtx.mounted) return;
    if (outcome.upgradeRequired != null) {
      await showPlanUpgradeDialog(
        tabCtx,
        outcome.upgradeRequired!,
        onUpgradeTap: () {
          final ctrl = DefaultTabController.maybeOf(tabCtx);
          if (ctrl != null && ctrl.length >= 4) ctrl.animateTo(3);
        },
      );
      return;
    }
    if (outcome.snackMessage != null) {
      showBrandedSnackBar(
        tabCtx,
        outcome.snackMessage!,
        backgroundColor: AppTheme.success,
        duration: const Duration(seconds: 4),
      );
      return;
    }
    if (outcome.previewContent != null) {
      await showExportPreviewSheet(
        tabCtx,
        title: outcome.previewTitle ?? 'Vista previa del informe',
        content: outcome.previewContent!,
        copiedSnackMessage: 'Informe copiado al portapapeles',
        scopedBrand: brand,
      );
    }
  }

  Future<void> _openCreateSiteSheet(
    BuildContext tabCtx,
    OrganizationSummary org,
    BrandTheme brand,
  ) async {
    final created = await showObsidianSheet<OrganizationSummary>(
      context: tabCtx,
      scopedBrand: brand,
      builder: (_) => _CreateSiteSheet(
        parentOrg: org,
        onPlanUpgradeRequired: (info) => showPlanUpgradeDialog(
          tabCtx,
          info,
          onUpgradeTap: () {
            final ctrl = DefaultTabController.maybeOf(tabCtx);
            if (ctrl != null && ctrl.length >= 4) ctrl.animateTo(3);
          },
        ),
      ),
    );
    if (created != null && mounted) {
      _invalidateAllOrgProviders();
      AppTheme.celebrate();
      showBrandedSnackBar(
        context,
        'Sede "${created.name}" añadida a la cadena',
        backgroundColor: AppTheme.success,
      );
    }
  }

  Future<void> _openOrgQuoteSheet(OrganizationSummary org, BrandTheme brand) async {
    final quote = await showObsidianSheet<QuoteRequest>(
      context: context,
      scopedBrand: brand,
      builder: (_) => _OrgQuoteSheet(org: org, annual: _annualBilling),
    );
    if (quote != null && mounted) {
      ref.invalidate(orgQuotesProvider(widget.orgId));
      AppTheme.celebrate();
      showBrandedSnackBar(
        context,
        'Presupuesto #${quote.id} registrado (${quote.estimatedMonthlyEur.toStringAsFixed(0)} €/mes)',
        backgroundColor: AppTheme.success,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final dashAsync = ref.watch(b2bDashboardProvider(widget.orgId));
    final org = dashAsync.valueOrNull?.organization;
    if (org != null) {
      _scheduleStaffSubscription(org.isKioskStaff ? widget.orgId : null);
    } else if (dashAsync.hasError) {
      _scheduleStaffSubscription(null);
    }
    if (org != null && !_billingCycleInitialized) {
      _billingCycleInitialized = true;
      _annualBilling = org.billingCycle.toUpperCase() == 'ANNUAL';
    }
    final scopedBrand = org != null ? brandThemeFromOrganization(org) : BrandTheme.of(context);
    final scopedTheme = AppTheme.buildDarkTheme(brand: scopedBrand);
    final orgType = org?.orgType ?? 'GYM';
    final isCorporate = org?.isCorporate ?? false;

    return Theme(
      data: scopedTheme,
      child: DefaultTabController(
        key: ValueKey('b2b_tabs_$orgType'),
        length: 5,
        child: Builder(
          builder: (tabCtx) => Scaffold(
            appBar: AppBar(
              leading: Navigator.canPop(context)
                  ? null
                  : IconButton(
                      tooltip: 'Volver a Clubs',
                      icon: const Icon(Icons.arrow_back_rounded),
                      onPressed: () => GoRouter.maybeOf(context)?.go('/club'),
                    ),
              title: Text(
                org?.name ?? 'Panel Dirección B2B',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              actions: [
                if (dashAsync.valueOrNull != null)
                  IconButton(
                    tooltip: 'Exportar informe ejecutivo',
                    icon: const Icon(Icons.download_rounded),
                    onPressed: () =>
                        _openExportSheet(tabCtx, dashAsync.valueOrNull!, scopedBrand),
                  ),
                PopupMenuButton<String>(
                  tooltip: 'Pantallas y herramientas',
                  icon: const Icon(Icons.more_vert_rounded),
                  onSelected: (action) {
                    switch (action) {
                      case 'kiosk':
                        context.push('/club/${widget.orgId}/kiosk');
                      case 'wallboard':
                        context.push('/club/${widget.orgId}/wallboard');
                      case 'refresh':
                        _refresh();
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'kiosk',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.qr_code_scanner_rounded, size: 20),
                        title: Text('Quiosco Recepción'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'wallboard',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.tv_rounded, size: 20),
                        title: Text('TV Wallboard'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'refresh',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.refresh_rounded, size: 20),
                        title: Text('Actualizar panel'),
                      ),
                    ),
                  ],
                ),
              ],
              bottom: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  const Tab(text: 'Resumen'),
                  Tab(text: isCorporate ? 'Bienestar RRHH' : 'Retención IA'),
                  const Tab(text: 'QR & Clases'),
                  const Tab(text: 'Licencia SaaS'),
                  const Tab(text: 'Coaching CRM'),
                ],
              ),
            ),
            body: HeroAtmosphere(
              primaryColor: scopedBrand.primary,
              secondaryColor: scopedBrand.secondary,
              child: dashAsync.when(
                loading: () => const ClubSkeleton(),
                error: (e, _) => ErrorState(apiErrorMessage(e), onRetry: _refresh),
                data: (dash) => TabBarView(
                  children: [
                    _buildOverviewTab(tabCtx, dash, scopedBrand),
                    isCorporate
                        ? _CorporateHrTab(
                            orgId: widget.orgId,
                            dash: dash,
                            brand: scopedBrand,
                            onPlanUpgrade: (info) => showPlanUpgradeDialog(
                              tabCtx,
                              info,
                              onUpgradeTap: () => DefaultTabController.maybeOf(tabCtx)?.animateTo(3),
                            ),
                            onExport: () => _openExportSheet(tabCtx, dash, scopedBrand),
                            onManageMember: (member) =>
                                _openMemberManageSheet(dash.organization, member, scopedBrand),
                            onApproveMember: (member) => _approvePendingMember(tabCtx, member),
                          )
                        : _buildRetentionTab(tabCtx, dash, scopedBrand),
                    _buildOperationsTab(tabCtx, dash, scopedBrand),
                    _buildSubscriptionTab(tabCtx, dash, scopedBrand),
                    _CoachingCrmTab(
                      orgId: widget.orgId,
                      org: dash.organization,
                      members: dash.members,
                      brand: scopedBrand,
                      onPlanUpgrade: (info) => showPlanUpgradeDialog(
                        tabCtx,
                        info,
                        onUpgradeTap: () => DefaultTabController.maybeOf(tabCtx)?.animateTo(3),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ TAB 1: OVERVIEW

  Widget _buildOverviewTab(BuildContext tabCtx, B2bDashboard dash, BrandTheme brand) {
    final org = dash.organization;
    final isWide = MediaQuery.sizeOf(context).width >= 960;

    final heroCard = _buildOverviewHero(tabCtx, dash, brand);
    final launchers = _buildDisplayLaunchers(org, brand);
    final liveKpis = _buildLiveOpsKpis(dash, brand);
    final peakChart = _buildPeakHoursChartCard(dash, brand);
    final healthDonut = _buildMembershipHealthCard(dash, brand);
    final sitesSection = (org.isChain || dash.childSitesCount > 0)
        ? _buildSitesOverviewSection(tabCtx, org, brand)
        : const SizedBox.shrink();
    final recentSection = _buildRecentCheckInsSection(dash, brand);

    return RefreshIndicator(
      color: brand.primary,
      backgroundColor: AppTheme.card,
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 48),
        children: [
          SizedBox(
            width: double.infinity,
            child: ResponsiveContainer.dashboard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 6, child: heroCard),
                        const SizedBox(width: 16),
                        Expanded(
                          flex: 5,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              liveKpis,
                              const SizedBox(height: 12),
                              launchers,
                            ],
                          ),
                        ),
                      ],
                    )
                  else ...[
                    heroCard,
                    const SizedBox(height: 12),
                    liveKpis,
                    const SizedBox(height: 12),
                    launchers,
                  ],

                  const SizedBox(height: 6),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 6, child: peakChart),
                        const SizedBox(width: 16),
                        Expanded(flex: 5, child: healthDonut),
                      ],
                    )
                  else ...[
                    peakChart,
                    healthDonut,
                  ],

                  if (dash.departments.isNotEmpty) ...[
                    const SectionHeader('Participación por departamentos'),
                    for (final d in dash.departments)
                      AppCard(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    d.department,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                ),
                                Text(
                                  '${d.participationPct.toStringAsFixed(0)}% activos',
                                  style: const TextStyle(
                                    color: AppTheme.success,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            AnimatedProgressBar(
                              value: (d.participationPct / 100.0).clamp(0.0, 1.0),
                              height: 7,
                              color: brand.primary,
                              trackColor: AppTheme.surface,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${d.activeMembers}/${d.members} empleados activos · ${d.totalWorkouts30d} entrenos este mes',
                              style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                            ),
                          ],
                        ),
                      ),
                  ],
                  sitesSection,
                  recentSection,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOverviewHero(BuildContext tabCtx, B2bDashboard dash, BrandTheme brand) {
    final org = dash.organization;

    // 1. Corporate HR Mode — zero gym MRR copy leak!
    if (org.isCorporate) {
      return AppCard(
        variant: AppCardVariant.hero,
        margin: EdgeInsets.zero,
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ClubLogoAvatar(logoUrl: org.logoUrl, orgType: org.orgType, size: 38, radius: 11),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'BIENESTAR CORPORATIVO · PANEL RRHH',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.label.copyWith(color: brand.secondary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: AnimatedCounter(
                    value: dash.activeParticipationPct,
                    suffix: '%',
                    duration: const Duration(milliseconds: 420),
                    style: AppTheme.display(40, color: AppTheme.success),
                  ),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: 6),
                    child: Text(
                      'participación activa de plantilla (14d)',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _kpi('EMPLEADOS', dash.totalMembers.toDouble(), brand.secondary),
                  const SizedBox(width: 8),
                  _kpi('RETENCIÓN', dash.retentionRatePct, AppTheme.success, suffix: '%'),
                  const SizedBox(width: 8),
                  _kpi('DEPTOS', dash.departments.length.toDouble(), brand.primary),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ElevatedButton.icon(
                  onPressed: () => DefaultTabController.maybeOf(tabCtx)?.animateTo(1),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: brand.primary,
                    foregroundColor: brand.onPrimary,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  ),
                  icon: const Icon(Icons.health_and_safety_rounded, size: 17),
                  label: const Text('Abrir Analítica RRHH & ROI'),
                ),
              ],
            ),
          ],
        ),
      );
    }

    // 2. Coach View (!isAdmin) — hides MRR / billing figures strictly!
    if (!org.isAdmin) {
      return AppCard(
        variant: AppCardVariant.hero,
        margin: EdgeInsets.zero,
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ClubLogoAvatar(logoUrl: org.logoUrl, orgType: org.orgType, size: 38, radius: 11),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'PANEL OPERATIVO DE ENTRENADOR',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.label.copyWith(color: brand.secondary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: AnimatedCounter(
                    value: dash.activeMembers.toDouble(),
                    duration: const Duration(milliseconds: 420),
                    style: AppTheme.display(40, color: AppTheme.success),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '${SpanishLabels.memberPluralLabel(org.orgType).toLowerCase()} activos de ${dash.totalMembers}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _kpi('RETENCIÓN', dash.retentionRatePct, AppTheme.success, suffix: '%'),
                  const SizedBox(width: 8),
                  _kpi('ACTIVOS 14D', dash.activeParticipationPct, brand.secondary, suffix: '%'),
                  const SizedBox(width: 8),
                  _kpi('EN RIESGO', dash.atRiskCount.toDouble(),
                      dash.atRiskCount > 0 ? AppTheme.error : AppTheme.success),
                ],
              ),
            ),
          ],
        ),
      );
    }

    // 3. Owner / Admin Gym, Studio or Chain Executive MRR Hero
    return AppCard(
      variant: AppCardVariant.hero,
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClubLogoAvatar(logoUrl: org.logoUrl, orgType: org.orgType, size: 38, radius: 11),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'INGRESOS Y RETENCIÓN DEL CLUB',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.label.copyWith(color: brand.secondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: AnimatedCounter(
                    value: dash.estimatedMrrEur,
                    suffix: ' €',
                    duration: const Duration(milliseconds: 420),
                    style: AppTheme.display(40, color: AppTheme.success),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              const Flexible(
                child: Padding(
                  padding: EdgeInsets.only(bottom: 6),
                  child: Text(
                    '/ mes MRR estimado',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _kpi('RETENCIÓN', dash.retentionRatePct, AppTheme.success, suffix: '%'),
                const SizedBox(width: 8),
                _kpi('ACTIVOS 14D', dash.activeParticipationPct, brand.secondary, suffix: '%'),
                const SizedBox(width: 8),
                _kpi('EN RIESGO', dash.atRiskCount.toDouble(),
                    dash.atRiskCount > 0 ? AppTheme.error : AppTheme.success),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLiveOpsKpis(B2bDashboard dash, BrandTheme brand) => IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: AppCard(
                margin: EdgeInsets.zero,
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('AFORO EN VIVO', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.label),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${dash.liveOccupancy}/${dash.organization.maxCapacity}',
                        maxLines: 1,
                        style: AppTheme.display(28, color: brand.secondary),
                      ),
                    ),
                    Text(
                      '${dash.occupancyPercent}% · ${dash.checkInsToday} hoy',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: AppCard(
                margin: EdgeInsets.zero,
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('SPOTTER IA CLUB', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.label),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        dash.avgVerifiedFormScore != null ? '${dash.avgVerifiedFormScore}%' : '--',
                        maxLines: 1,
                        style: AppTheme.display(28, color: brand.primary),
                      ),
                    ),
                    Text(
                      '${dash.totalMembers} ${SpanishLabels.memberPluralLabel(dash.organization.orgType).toLowerCase()}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );

  Widget _buildDisplayLaunchers(OrganizationSummary org, BrandTheme brand) => Row(
        children: [
          Expanded(
            child: AppCard(
              margin: EdgeInsets.zero,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              onTap: () => context.push('/club/${org.id}/kiosk'),
              child: Row(
                children: [
                  Icon(Icons.qr_code_scanner_rounded, color: brand.secondary, size: 22),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Quiosco', maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                        Text('Recepción HID', maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10.5, color: AppTheme.textSecondary)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: AppCard(
              margin: EdgeInsets.zero,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              onTap: () => context.push('/club/${org.id}/wallboard'),
              child: Row(
                children: [
                  Icon(Icons.tv_rounded, color: brand.primary, size: 22),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Wallboard', maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                        Text('Pantalla TV', maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10.5, color: AppTheme.textSecondary)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );

  Widget _buildPeakHoursChartCard(B2bDashboard dash, BrandTheme brand) {
    final peaks = dash.peakHours;
    final rawMax = peaks.fold<double>(
      1.0,
      (m, e) => e.checkIns > m ? e.checkIns.toDouble() : m,
    );
    final maxY = (rawMax.isFinite && rawMax > 0) ? (rawMax * 1.25) : 5.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Horas punta de acceso (14 días)'),
        AppCard(
          padding: const EdgeInsets.fromLTRB(14, 18, 14, 12),
          child: peaks.isEmpty
              ? const SizedBox(
                  height: 110,
                  child: Center(
                    child: Text('Sin accesos registrados todavía',
                        style: TextStyle(color: AppTheme.textSecondary, fontSize: 13)),
                  ),
                )
              : SizedBox(
                  height: 160,
                  child: BarChart(
                    BarChartData(
                      alignment: BarChartAlignment.spaceAround,
                      maxY: maxY,
                      barTouchData: BarTouchData(
                        enabled: true,
                        touchTooltipData: BarTouchTooltipData(
                          tooltipBgColor: AppTheme.cardHigh,
                          tooltipRoundedRadius: 10,
                          getTooltipItem: (group, _, rod, __) {
                            final idx = group.x;
                            final label = (idx >= 0 && idx < peaks.length) ? peaks[idx].label : '';
                            return BarTooltipItem(
                              '$label\n${rod.toY.toStringAsFixed(0)} accesos',
                              const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 11.5,
                              ),
                            );
                          },
                        ),
                      ),
                      titlesData: FlTitlesData(
                        show: true,
                        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 24,
                            getTitlesWidget: (v, _) {
                              final i = v.toInt();
                              if (i < 0 || i >= peaks.length) return const SizedBox.shrink();
                              return Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  peaks[i].label,
                                  style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      gridData: const FlGridData(show: false),
                      borderData: FlBorderData(show: false),
                      barGroups: List.generate(
                        peaks.length,
                        (i) => BarChartGroupData(
                          x: i,
                          barRods: [
                            BarChartRodData(
                              toY: peaks[i].checkIns.toDouble().clamp(0.0, maxY),
                              width: peaks.length > 8 ? 12 : 18,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(7)),
                              gradient: LinearGradient(
                                colors: [brand.primary, brand.secondary],
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                              ),
                              backDrawRodData: BackgroundBarChartRodData(
                                show: true,
                                toY: maxY,
                                color: AppTheme.surface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildMembershipHealthCard(B2bDashboard dash, BrandTheme brand) {
    final active = dash.activeMembers;
    final trial = dash.trialMembers;
    final expired = dash.expiredMembers;
    final other =
        (dash.totalMembers - active - trial - expired).clamp(0, math.max(0, dash.totalMembers)).toInt();
    final total = active + trial + expired + other;

    final slices = <({String label, int count, Color color})>[
      if (active > 0) (label: SpanishLabels.membershipStatusLabel('ACTIVE'), count: active, color: AppTheme.success),
      if (trial > 0) (label: SpanishLabels.membershipStatusLabel('TRIAL'), count: trial, color: brand.secondary),
      if (expired > 0) (label: SpanishLabels.membershipStatusLabel('EXPIRED'), count: expired, color: AppTheme.error),
      if (other > 0) (label: SpanishLabels.membershipStatusLabel('PAUSED'), count: other, color: AppTheme.warning),
    ];
    final safeTouched =
        (_touchedPieIndex >= 0 && _touchedPieIndex < slices.length) ? _touchedPieIndex : -1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Salud de Membresías'),
        AppCard(
          padding: const EdgeInsets.all(16),
          child: total == 0
              ? const SizedBox(
                  height: 110,
                  child: Center(
                    child: Text('Sin miembros registrados todavía',
                        style: TextStyle(color: AppTheme.textSecondary)),
                  ),
                )
              : Row(
                  children: [
                    SizedBox(
                      width: 124,
                      height: 124,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          PieChart(
                            PieChartData(
                              sectionsSpace: 3,
                              centerSpaceRadius: 34,
                              pieTouchData: PieTouchData(
                                enabled: true,
                                touchCallback: (event, resp) {
                                  if (!event.isInterestedForInteractions ||
                                      resp == null ||
                                      resp.touchedSection == null) {
                                    if (_touchedPieIndex != -1) {
                                      setState(() => _touchedPieIndex = -1);
                                    }
                                    return;
                                  }
                                  final idx = resp.touchedSection!.touchedSectionIndex;
                                  if (idx != _touchedPieIndex) {
                                    setState(() => _touchedPieIndex = idx);
                                  }
                                },
                              ),
                              sections: [
                                for (var i = 0; i < slices.length; i++)
                                  PieChartSectionData(
                                    value: slices[i].count.toDouble(),
                                    color: slices[i].color,
                                    radius: i == safeTouched ? 26 : 22,
                                    showTitle: false,
                                  ),
                              ],
                            ),
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                safeTouched >= 0 ? '${slices[safeTouched].count}' : '$total',
                                style: AppTheme.display(
                                  22,
                                  color: safeTouched >= 0
                                      ? slices[safeTouched].color
                                      : AppTheme.textPrimary,
                                ),
                              ),
                              Text(
                                safeTouched >= 0
                                    ? slices[safeTouched].label.toUpperCase()
                                    : 'TOTAL',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 8.5, color: AppTheme.textSecondary),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final s in slices)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                children: [
                                  Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      color: s.color,
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      s.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12.5),
                                    ),
                                  ),
                                  Text(
                                    '${s.count}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: s.color,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildSitesOverviewSection(BuildContext tabCtx, OrganizationSummary org, BrandTheme brand) {
    final sitesAsync = ref.watch(orgSitesProvider(widget.orgId));
    return sitesAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (sites) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            'Sedes de la Cadena (${sites.length})',
            action: org.isAdmin ? '+ Nueva sede' : null,
            onAction: org.isAdmin ? () => _openCreateSiteSheet(tabCtx, org, brand) : null,
          ),
          if (sites.isEmpty)
            const AppCard(
              child: Text(
                'Aún no has creado sedes secundarias. Añade una sede para consolidar métricas.',
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
              ),
            )
          else
            for (final s in sites)
              AppCard(
                padding: const EdgeInsets.all(14),
                onTap: () => context.push('/club/${s.id}/b2b'),
                child: Row(
                  children: [
                    ClubLogoAvatar(logoUrl: s.logoUrl, orgType: s.orgType, size: 40, radius: 12),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text(
                            '${s.siteLabel ?? s.city ?? 'Sede'} · ${s.memberCount} socios · Aforo ${s.currentOccupancy}/${s.maxCapacity}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildRecentCheckInsSection(B2bDashboard dash, BrandTheme brand) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader('Últimos accesos registrados'),
          if (dash.recentCheckIns.isEmpty)
            const AppCard(
              child: Text(
                'Todavía no hay fichajes registrados.',
                style: TextStyle(color: AppTheme.textSecondary),
              ),
            )
          else
            AppCard(
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  children: [
                    for (final c in dash.recentCheckIns.take(6))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          c.isActiveInside ? Icons.login_rounded : Icons.verified_user_rounded,
                          color: c.isActiveInside ? AppTheme.success : brand.secondary,
                          size: 20,
                        ),
                        title: Row(
                          children: [
                            Flexible(
                              child: Text(
                                c.memberName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                              ),
                            ),
                            if (c.isActiveInside) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppTheme.success.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: AppTheme.success),
                                ),
                                child: const Text(
                                  'EN SALA',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.success,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        subtitle: Text(
                          'Método: ${SpanishLabels.checkInMethodLabel(c.method)}',
                          style: const TextStyle(fontSize: 11),
                        ),
                        trailing: Text(
                          DateFormat('dd/MM HH:mm').format(c.checkedInAt),
                          style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      );

  // ------------------------------------------------------------------ TAB 2: RETENTION RADAR

  Widget _buildRetentionTab(BuildContext tabCtx, B2bDashboard dash, BrandTheme brand) {
    final org = dash.organization;
    final myUserId = ref.watch(currentUserIdProvider);
    final retentionAsync = ref.watch(retentionSummaryProvider(widget.orgId));
    final retentionUpgrade =
        retentionAsync.hasError ? parsePlanUpgradeError(retentionAsync.error!) : null;
    final isStarterLocked = retentionUpgrade != null || org.effectiveTier.toUpperCase() == 'STARTER';
    final summary = retentionAsync.valueOrNull;
    final q = _retentionSearch.trim().toLowerCase();
    final pendingCount = dash.members.where((m) => m.membershipStatus == 'PENDING').length;

    final filtered = dash.members.where((m) {
      if (_retentionFilter == 'PENDING' && m.membershipStatus != 'PENDING') return false;
      if (_retentionFilter == 'AT_RISK' && m.churnRiskScore < 50) return false;
      if (_retentionFilter == 'HIGH_CRIT' &&
          m.churnRiskLevel != 'HIGH' &&
          m.churnRiskLevel != 'CRITICAL') {
        return false;
      }
      if (_retentionFilter == 'ACTIVE' && m.membershipStatus != 'ACTIVE') return false;
      if (_retentionFilter == 'EXPIRED' && m.membershipStatus != 'EXPIRED') return false;
      if (q.isEmpty) return true;
      return m.displayName.toLowerCase().contains(q) ||
          m.username.toLowerCase().contains(q) ||
          m.planName.toLowerCase().contains(q);
    }).toList();

    return RefreshIndicator(
      color: brand.primary,
      backgroundColor: AppTheme.card,
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 48),
        children: [
          SizedBox(
            width: double.infinity,
            child: ResponsiveContainer.dashboard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isStarterLocked)
                    AppCard(
                      key: const Key('retention_starter_teaser'),
                      glow: AppTheme.warning,
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.workspace_premium_rounded,
                                color: AppTheme.warning,
                                size: 22,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'RADAR IA & PLAYBOOKS · PLAN PRO',
                                      style: AppTheme.label.copyWith(color: AppTheme.warning),
                                    ),
                                    Text(
                                      retentionUpgrade?.message ??
                                          'Activa Plan Pro para desbloquear Playbooks automáticos, ofertas WIN-XXXXX y atribución de MRR Rescatado.',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Align(
                            alignment: Alignment.centerRight,
                            child: ElevatedButton.icon(
                              onPressed: () =>
                                  DefaultTabController.maybeOf(tabCtx)?.animateTo(3),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.warning,
                                foregroundColor: pickOnColor(AppTheme.warning),
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              ),
                              icon: const Icon(Icons.upgrade_rounded, size: 16),
                              label: const Text('Desbloquear Plan Pro', style: TextStyle(fontSize: 12)),
                            ),
                          ),
                        ],
                      ),
                    )
                  else ...[
                    AppCard(
                      glow: dash.atRiskCount > 0 ? AppTheme.warning : AppTheme.success,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              IconBadge(
                                dash.atRiskCount > 0
                                    ? Icons.radar_rounded
                                    : Icons.verified_rounded,
                                gradient: dash.atRiskCount > 0
                                    ? AppTheme.fireGradient
                                    : AppTheme.successGradient,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('RADAR IA ANTI-ABANDONO', style: AppTheme.label),
                                    Text(
                                      dash.atRiskCount > 0
                                          ? (org.isAdmin
                                              ? '${dash.atRiskCount} ${SpanishLabels.memberPluralLabel(org.orgType).toLowerCase()} en riesgo · ${dash.mrrAtRiskEur.toStringAsFixed(0)} €/mes en juego'
                                              : '${dash.atRiskCount} ${SpanishLabels.memberPluralLabel(org.orgType).toLowerCase()} requieren seguimiento proactivo')
                                          : 'Toda tu comunidad está activa y saludable',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (org.isAdmin) ...[
                            const SizedBox(height: 10),
                            IntrinsicHeight(
                              key: const Key('retention_roi_proof_strip'),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _kpi(
                                    'MRR RESCATADO (30D)',
                                    summary?.recoveredMrr30dEur ?? 0.0,
                                    AppTheme.success,
                                    suffix: ' €',
                                  ),
                                  const SizedBox(width: 6),
                                  _kpi(
                                    'MRR EN RIESGO',
                                    dash.mrrAtRiskEur,
                                    AppTheme.warning,
                                    suffix: ' €',
                                  ),
                                  const SizedBox(width: 6),
                                  _kpi(
                                    'VENCIDOS RECUP.',
                                    dash.recoverableExpiredMrrEur,
                                    brand.secondary,
                                    suffix: ' €',
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (retentionAsync.hasError &&
                              retentionUpgrade == null &&
                              retentionAsync.error is! UnauthenticatedException) ...[
                            const SizedBox(height: 8),
                            Row(
                              key: const Key('retention_summary_error_row'),
                              children: [
                                const Icon(Icons.warning_amber_rounded,
                                    size: 16, color: AppTheme.warning),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    apiErrorMessage(retentionAsync.error!),
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () =>
                                      ref.invalidate(retentionSummaryProvider(widget.orgId)),
                                  child: const Text('Reintentar', style: TextStyle(fontSize: 11.5)),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              OutlinedButton.icon(
                                key: const Key('retention_playbooks_btn'),
                                onPressed: () => _openRetentionPlaybooksSheet(
                                  tabCtx,
                                  brand,
                                  canEdit: org.isAdmin,
                                ),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  visualDensity: VisualDensity.compact,
                                ),
                                icon: Icon(Icons.auto_mode_rounded, size: 15, color: brand.secondary),
                                label: Text(
                                  summary != null
                                      ? 'Playbooks IA (${summary.playbooks.where((p) => p.active).length})'
                                      : 'Playbooks IA',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              ElevatedButton.icon(
                                key: const Key('retention_batch_outreach_btn'),
                                onPressed: () =>
                                    _openBatchOutreachSheet(tabCtx, dash.members, brand),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: brand.primary,
                                  foregroundColor: brand.onPrimary,
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  visualDensity: VisualDensity.compact,
                                ),
                                icon: const Icon(Icons.campaign_rounded, size: 15),
                                label: const Text('Campaña lote', style: TextStyle(fontSize: 12)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],

                  // Search & Filters
                  TextField(
                    controller: _retentionSearchCtrl,
                    onChanged: (v) => setState(() => _retentionSearch = v),
                    decoration: InputDecoration(
                      hintText: 'Buscar por nombre, @usuario o tarifa...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _retentionSearch.isNotEmpty
                          ? IconButton(
                              tooltip: 'Limpiar búsqueda',
                              icon: const Icon(Icons.clear_rounded, size: 18),
                              onPressed: () {
                                _retentionSearchCtrl.clear();
                                setState(() => _retentionSearch = '');
                              },
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final f in [
                        ('ALL', 'Todos'),
                        (
                          'PENDING',
                          pendingCount > 0 ? 'Pendientes ($pendingCount)' : 'Pendientes',
                        ),
                        ('AT_RISK', 'En riesgo'),
                        ('HIGH_CRIT', 'Crítico / Alto'),
                        ('ACTIVE', 'Activos'),
                        ('EXPIRED', 'Vencidos'),
                      ])
                        ChoiceChip(
                          key: Key('retention_filter_${f.$1}'),
                          label: Text(f.$2),
                          selected: _retentionFilter == f.$1,
                          onSelected: (_) => setState(() => _retentionFilter = f.$1),
                        ),
                    ],
                  ),

                  SectionHeader(
                    'Roster de ${SpanishLabels.memberPluralLabel(org.orgType).toLowerCase()} (${filtered.length})',
                  ),
                  if (filtered.isEmpty)
                    const AppCard(
                      child: Text(
                        'No hay miembros que coincidan con los filtros seleccionados.',
                        style: TextStyle(color: AppTheme.textSecondary),
                      ),
                    )
                  else
                    for (final m in filtered)
                      _buildMemberCard(
                        tabCtx,
                        org,
                        m,
                        brand,
                        isSelf: myUserId == m.userId,
                      ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMemberCard(
    BuildContext tabCtx,
    OrganizationSummary org,
    OrganizationMemberItem m,
    BrandTheme brand, {
    required bool isSelf,
  }) {
    final riskColor = SpanishLabels.churnRiskColor(m.churnRiskLevel);
    final riskLabel = SpanishLabels.churnRiskLabel(m.churnRiskLevel);
    final roleLabel = SpanishLabels.roleLabel(m.role, orgType: org.orgType);
    final statusLabel = SpanishLabels.membershipStatusLabel(m.membershipStatus);
    final canManage = _canEditMember(org, m, isSelf);
    final pricePart = org.isAdmin ? ' (${m.monthlyPriceEur.toStringAsFixed(2)} €)' : '';

    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${m.displayName} (@${m.username})',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$roleLabel · ${m.planName}$pricePart · $statusLabel',
                      style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: riskColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: riskColor),
                ),
                child: Text(
                  '$riskLabel (${m.churnRiskScore})',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: riskColor),
                ),
              ),
            ],
          ),
          if (m.churnReason.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(m.churnReason, style: TextStyle(fontSize: 12, color: riskColor)),
          ],
          const SizedBox(height: 4),
          Text(
            '30d: ${m.sessionsLast30Days} entrenos · ${m.checkInsLast30Days} visitas'
            '${m.avgFormScore != null ? ' · Spotter ${m.avgFormScore}%' : ''}'
            '${m.assignedCoachName != null ? ' · Coach: ${m.assignedCoachName}' : ''}',
            style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (m.membershipStatus == 'PENDING' && org.isAdmin)
                ElevatedButton.icon(
                  key: Key('approve_pending_member_${m.userId}'),
                  onPressed: _busy ? null : () => _approvePendingMember(tabCtx, m),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.success,
                    foregroundColor: pickOnColor(AppTheme.success),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                  icon: const Icon(Icons.check_circle_rounded, size: 15),
                  label: const Text('Aprobar', style: TextStyle(fontSize: 12)),
                ),
              OutlinedButton.icon(
                onPressed: () => context.push('/club/${org.id}/coaching/client/${m.userId}'),
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6)),
                icon: Icon(Icons.person_search_rounded, size: 15, color: brand.secondary),
                label: const Text('Dossier 360°', style: TextStyle(fontSize: 12)),
              ),
              if (!isSelf)
                OutlinedButton.icon(
                  onPressed: () => _openOutreachDialog(m, brand),
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6)),
                  icon: const Icon(Icons.chat_rounded, size: 15, color: AppTheme.accent),
                  label: const Text('Rescatar', style: TextStyle(fontSize: 12)),
                ),
              if (!isSelf &&
                  m.role == 'MEMBER' &&
                  m.membershipStatus != 'PENDING' &&
                  m.membershipStatus != 'LEFT')
                OutlinedButton.icon(
                  key: Key('winback_offer_btn_${m.userId}'),
                  onPressed: () => _openWinBackOfferSheet(tabCtx, m, brand),
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6)),
                  icon: const Icon(Icons.local_offer_rounded, size: 15, color: AppTheme.warning),
                  label: const Text('Oferta WIN', style: TextStyle(fontSize: 12)),
                ),
              OutlinedButton.icon(
                onPressed: () => _openAssignRoutineSheet(m, brand),
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6)),
                icon: Icon(Icons.assignment_add, size: 15, color: brand.primary),
                label: const Text('Asignar rutina', style: TextStyle(fontSize: 12)),
              ),
              if (canManage)
                OutlinedButton.icon(
                  onPressed: () => _openMemberManageSheet(org, m, brand),
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6)),
                  icon: const Icon(Icons.tune_rounded, size: 15),
                  label: const Text('Cuota / Rol', style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ TAB 3: QR & CLASES

  Widget _buildOperationsTab(BuildContext tabCtx, B2bDashboard dash, BrandTheme brand) {
    final org = dash.organization;
    final detailAsync = ref.watch(organizationDetailProvider(widget.orgId));
    final scheduledClasses = detailAsync.valueOrNull?.upcomingClasses ?? const <GymClassItem>[];
    final activeInsideIds = dash.recentCheckIns
        .where((c) => c.isActiveInside)
        .map((c) => c.userId)
        .toSet();
    final q = _opsSearch.trim().toLowerCase();
    final filteredMembers = dash.members.where((m) {
      if (q.isEmpty) return true;
      return m.displayName.toLowerCase().contains(q) || m.username.toLowerCase().contains(q);
    }).toList();

    return RefreshIndicator(
      color: brand.primary,
      backgroundColor: AppTheme.card,
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 48),
        children: [
        SizedBox(
          width: double.infinity,
          child: ResponsiveContainer.dashboard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Reception QR Validator
                const SectionHeader('Consola de Control de Acceso QR'),
                AppCard(
                  glow: brand.secondary,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _qrInputCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Código de pase QR o token',
                          hintText: 'CGPASS:GYM-XXXXX:TOKEN',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      GradientButton(
                        label: 'Validar pase y registrar entrada',
                        icon: Icons.qr_code_scanner_rounded,
                        height: 48,
                        onPressed: _busy
                            ? null
                            : () {
                                final code = _qrInputCtrl.text.trim();
                                if (code.isEmpty) {
                                  showBrandedSnackBar(context, 'Introduce o pega un código de pase QR');
                                  return;
                                }
                                _validateQrPass(tabCtx: tabCtx, passCode: code);
                              },
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _busy
                                  ? null
                                  : () {
                                      final code = _qrInputCtrl.text.trim();
                                      if (code.isEmpty) {
                                        showBrandedSnackBar(context, 'Introduce el pase para registrar salida');
                                        return;
                                      }
                                      _validateQrPass(tabCtx: tabCtx, passCode: code, isCheckOut: true);
                                    },
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                              ),
                              icon: const Icon(Icons.logout_rounded, size: 16),
                              label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Registrar salida')),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => context.push('/club/${widget.orgId}/kiosk'),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                              ),
                              icon: Icon(Icons.fullscreen_rounded, size: 16, color: brand.secondary),
                              label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Modo Quiosco')),
                            ),
                          ),
                        ],
                      ),
                      if (_lastCheckIn != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: (_lastCheckIn!.accessGranted ? AppTheme.success : AppTheme.error)
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _lastCheckIn!.accessGranted ? AppTheme.success : AppTheme.error,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _lastCheckIn!.accessGranted
                                    ? Icons.check_circle_rounded
                                    : Icons.block_rounded,
                                color: _lastCheckIn!.accessGranted ? AppTheme.success : AppTheme.error,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(_lastCheckIn!.memberName,
                                        style: const TextStyle(fontWeight: FontWeight.w700)),
                                    Text(_lastCheckIn!.message, style: const TextStyle(fontSize: 12)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // Compact Quick Actions Row (keeps Active Classes within -500 drag!)
                Row(
                  children: [
                    Expanded(
                      child: AppCard(
                        padding: const EdgeInsets.all(12),
                        onTap: () => _openCreateClassSheet(brand),
                        child: Row(
                          children: [
                            Icon(Icons.event_available_rounded, color: brand.primary, size: 22),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Programar clase',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AppCard(
                        padding: const EdgeInsets.all(12),
                        onTap: () => _openAnnouncementSheet(brand),
                        child: const Row(
                          children: [
                            Icon(Icons.campaign_rounded, color: AppTheme.fire, size: 22),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Publicar aviso',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                // Active Classes
                if (scheduledClasses.isNotEmpty) ...[
                  SectionHeader('Clases activas (${scheduledClasses.length})'),
                  for (final cls in scheduledClasses)
                    AppCard(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        if (cls.isRecurring) ...[
                                          Icon(Icons.repeat_rounded, size: 13, color: brand.primary),
                                          const SizedBox(width: 4),
                                        ],
                                        Expanded(
                                          child: Text(
                                            '${DateFormat('EEE d · HH:mm', 'es').format(cls.startTime)} · ${cls.room ?? 'Sala'} · ${SpanishLabels.classCategoryLabel(cls.category)}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: brand.secondary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    Text(cls.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                                    Text(
                                      '${cls.coachName} · ${cls.confirmedCount}/${cls.capacity} plazas${cls.waitlistCount > 0 ? ' (+${cls.waitlistCount} espera)' : ''}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Cancelar clase',
                                visualDensity: VisualDensity.compact,
                                onPressed: _busy ? null : () => _confirmCancelClass(cls),
                                icon: const Icon(Icons.event_busy_rounded, color: AppTheme.error, size: 20),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              onPressed: _busy ? null : () => _openClassRosterSheet(cls, brand),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                visualDensity: VisualDensity.compact,
                                side: BorderSide(color: brand.secondary.withValues(alpha: 0.6)),
                              ),
                              icon: Icon(Icons.fact_check_rounded, size: 15, color: brand.secondary),
                              label: const Text(
                                'Asistencia',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],

                // Searchable quick manual check-in / check-out
                const SectionHeader('Fichaje rápido en recepción'),
                if (dash.members.length > 5) ...[
                  TextField(
                    controller: _opsSearchCtrl,
                    onChanged: (v) => setState(() => _opsSearch = v),
                    decoration: const InputDecoration(
                      hintText: 'Filtrar socio para entrada / salida...',
                      prefixIcon: Icon(Icons.search_rounded, size: 18),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: filteredMembers.take(20).map((m) {
                    final inside = activeInsideIds.contains(m.userId);
                    return ActionChip(
                      avatar: Icon(
                        inside ? Icons.logout_rounded : Icons.login_rounded,
                        size: 15,
                        color: inside ? AppTheme.accent : AppTheme.success,
                      ),
                      label: Text(inside ? '${m.displayName} (EN SALA)' : m.displayName),
                      onPressed: _busy
                          ? null
                          : () => _validateQrPass(
                                tabCtx: tabCtx,
                                memberUserId: m.userId,
                                isCheckOut: inside,
                              ),
                    );
                  }).toList(),
                ),

                // Broadcast Announcements v2 Manager
                _buildAnnouncementsManagerSection(
                  tabCtx,
                  brand,
                  fallback: detailAsync.valueOrNull?.announcements ?? const [],
                ),

                // Digital Waiver & PAR-Q+ Compliance Section
                _buildWaiverComplianceSection(tabCtx, org, brand),

                // Immutable Audit Log Viewer (Admin only)
                if (org.isAdmin)
                  _buildAuditLogViewerSection(tabCtx, org, dash.members, brand),
              ],
            ),
          ),
        ),
      ],
      ),
    );
  }

  Widget _buildAnnouncementsManagerSection(
    BuildContext tabCtx,
    BrandTheme brand, {
    required List<ClubAnnouncement> fallback,
  }) {
    final annAsync = ref.watch(orgAnnouncementsProvider(widget.orgId));
    final items = (annAsync.valueOrNull != null && annAsync.valueOrNull!.isNotEmpty)
        ? annAsync.valueOrNull!
        : fallback;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Avisos y Comunicados v2 (${items.length})',
          action: '+ Nuevo aviso',
          onAction: () => _openAnnouncementSheet(brand),
        ),
        if (items.isEmpty)
          const AppCard(
            child: Text(
              'Publica comunicados segmentados por departamento o prioridad con seguimiento de lectura.',
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
            ),
          )
        else
          for (final ann in items.take(8))
            AppCard(
              padding: const EdgeInsets.all(14),
              glow: ann.isUrgent ? AppTheme.error : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (ann.pinned)
                        const Padding(
                          padding: EdgeInsets.only(right: 6, top: 2),
                          child: Icon(Icons.push_pin_rounded, size: 14, color: AppTheme.warning),
                        ),
                      Expanded(
                        child: Text(
                          ann.title,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: AppTheme.success.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppTheme.success.withValues(alpha: 0.45)),
                        ),
                        child: Text(
                          '${ann.readRatePct.toStringAsFixed(0)}% leído (${ann.readCount})',
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.success,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    ann.content,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (ann.isUrgent)
                        _OpsTag(label: 'URGENTE', color: AppTheme.error)
                      else if (ann.isImportant)
                        _OpsTag(label: 'IMPORTANTE', color: AppTheme.warning),
                      _OpsTag(
                        label: switch (ann.audienceScope.toUpperCase()) {
                          'DEPARTMENT' => 'Depto: ${ann.targetDepartment ?? ''}',
                          'COACH_CLIENTS' => 'Clientes coach',
                          'AT_RISK' => 'Socios en riesgo',
                          _ => 'Todos',
                        },
                        color: brand.secondary,
                      ),
                      TextButton.icon(
                        key: Key('ann_pin_btn_${ann.id}'),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        ),
                        onPressed: _busy ? null : () => _toggleAnnouncementPin(tabCtx, ann),
                        icon: Icon(
                          ann.pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                          size: 14,
                        ),
                        label: Text(ann.pinned ? 'Desfijar' : 'Fijar', style: const TextStyle(fontSize: 11.5)),
                      ),
                      TextButton.icon(
                        key: Key('ann_edit_btn_${ann.id}'),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        ),
                        onPressed: _busy ? null : () => _openAnnouncementSheet(brand, existing: ann),
                        icon: const Icon(Icons.edit_outlined, size: 14),
                        label: const Text('Editar', style: TextStyle(fontSize: 11.5)),
                      ),
                      TextButton.icon(
                        key: Key('ann_delete_btn_${ann.id}'),
                        style: TextButton.styleFrom(
                          foregroundColor: AppTheme.error,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        ),
                        onPressed: _busy ? null : () => _deleteAnnouncement(tabCtx, ann),
                        icon: const Icon(Icons.delete_outline_rounded, size: 14),
                        label: const Text('Eliminar', style: TextStyle(fontSize: 11.5)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
      ],
    );
  }

  Widget _buildWaiverComplianceSection(
    BuildContext tabCtx,
    OrganizationSummary org,
    BrandTheme brand,
  ) {
    final complianceAsync = ref.watch(waiverComplianceProvider(widget.orgId));
    return complianceAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (e, _) {
        if (e is UnauthenticatedException) return const SizedBox.shrink();
        final upgrade = parsePlanUpgradeError(e);
        if (upgrade != null) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeader('Cumplimiento Waiver & PAR-Q+'),
              AppCard(
                glow: AppTheme.warning,
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    const Icon(Icons.health_and_safety_rounded, color: AppTheme.warning),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        upgrade.message,
                        style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                      ),
                    ),
                    TextButton(
                      onPressed: () => DefaultTabController.maybeOf(tabCtx)?.animateTo(3),
                      child: const Text('Ver planes'),
                    ),
                  ],
                ),
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeader('Cumplimiento Waiver & PAR-Q+'),
            AppCard(
              key: const Key('waiver_compliance_error_card'),
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const Icon(Icons.cloud_off_rounded, color: AppTheme.warning, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      apiErrorMessage(e),
                      style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                    ),
                  ),
                  TextButton(
                    key: const Key('waiver_compliance_retry_btn'),
                    onPressed: () => ref.invalidate(waiverComplianceProvider(widget.orgId)),
                    child: const Text('Recargar'),
                  ),
                ],
              ),
            ),
          ],
        );
      },
      data: (c) {
        final filtered = c.members.where((m) {
          switch (_waiverFilter) {
            case 'UNSIGNED':
              return !m.signedCurrentVersion;
            case 'MEDICAL':
              return m.clearanceStatus?.toUpperCase() == 'MEDICAL_REVIEW_REQUIRED' ||
                  m.clearanceStatus?.toUpperCase() == 'RESTRICTED' ||
                  m.parqFlagged;
            case 'SIGNED':
              return m.signedCurrentVersion;
            default:
              return true;
          }
        }).toList();

        return Column(
          key: const Key('waiver_compliance_section'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(
              'Cumplimiento Waiver & PAR-Q+ (v${c.currentVersionNumber})',
              action: org.isAdmin ? 'Editar plantilla' : null,
              onAction: org.isAdmin ? () => _openWaiverTemplateEditor(tabCtx, brand) : null,
            ),
            AppCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _kpi('FIRMADOS', c.signedCurrentCount.toDouble(), AppTheme.success),
                        const SizedBox(width: 6),
                        _kpi('PENDIENTES', c.pendingSignatureCount.toDouble(),
                            c.pendingSignatureCount > 0 ? AppTheme.warning : AppTheme.success),
                        const SizedBox(width: 6),
                        _kpi('REV. MÉDICA', c.medicalReviewCount.toDouble(),
                            c.medicalReviewCount > 0 ? AppTheme.error : AppTheme.success),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final f in const [
                        ('ALL', 'Todos'),
                        ('UNSIGNED', 'Pendientes'),
                        ('MEDICAL', 'Revisión médica'),
                        ('SIGNED', 'Firmados'),
                      ])
                        ChoiceChip(
                          key: Key('waiver_filter_${f.$1}'),
                          label: Text(f.$2),
                          selected: _waiverFilter == f.$1,
                          onSelected: (_) => setState(() => _waiverFilter = f.$1),
                        ),
                      if (org.isAdmin)
                        ActionChip(
                          key: const Key('edit_waiver_template_btn'),
                          avatar: Icon(Icons.edit_document, size: 15, color: brand.secondary),
                          label: const Text('Plantilla Waiver'),
                          onPressed: () => _openWaiverTemplateEditor(tabCtx, brand),
                        ),
                    ],
                  ),
                  if (filtered.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    for (final m in filtered.take(10))
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: m.clearanceStatus == 'MEDICAL_REVIEW_REQUIRED'
                                ? AppTheme.warning.withValues(alpha: 0.65)
                                : AppTheme.border,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${m.displayName} (@${m.username})',
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                  ),
                                  Text(
                                    m.signedCurrentVersion
                                        ? 'v${m.signedVersionNumber ?? c.currentVersionNumber} · ${parqClearanceLabel(m.clearanceStatus)}'
                                            '${m.emergencyContactPhone != null ? ' · ICE ${m.emergencyContactPhone}' : ''}'
                                        : 'Sin firmar versión actual (v${c.currentVersionNumber})',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: m.signedCurrentVersion
                                          ? parqClearanceColor(m.clearanceStatus)
                                          : AppTheme.warning,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (m.clearanceStatus == 'MEDICAL_REVIEW_REQUIRED' ||
                                m.clearanceStatus == 'RESTRICTED')
                              if (org.isAdmin)
                                ElevatedButton(
                                  key: Key('clear_medical_hold_${m.userId}'),
                                  onPressed: _busy ? null : () => _clearMedicalHold(tabCtx, m),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppTheme.success,
                                    foregroundColor: pickOnColor(AppTheme.success),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  ),
                                  child: const Text('Aprobar aptitud', style: TextStyle(fontSize: 11.5)),
                                )
                              else
                                const _OpsTag(label: 'REV. ADMIN', color: AppTheme.warning),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  static const _kAuditActionFilters = <(String?, String)>[
    (null, 'Todos'),
    ('WAIVER_ACCEPTED', 'Waiver firmado'),
    ('KIOSK_WAIVER_OVERRIDDEN', 'Override quiosco'),
    ('WAIVER_CLEARANCE_UPDATED', 'Aptitud médica'),
    ('PT_PACK_CREATED', 'Bono PT creado'),
    ('PT_CREDIT_CONSUMED', 'Sesión PT'),
    ('RETENTION_OFFER_SENT', 'Oferta WIN'),
    ('RETENTION_OFFER_REDEEMED', 'WIN canjeado'),
    ('MEMBER_UPDATED', 'Socio editado'),
    ('ANNOUNCEMENT_CREATED', 'Aviso creado'),
    ('SUBSCRIPTION_UPDATED', 'Plan / Marca'),
  ];

  Widget _buildAuditLogViewerSection(
    BuildContext tabCtx,
    OrganizationSummary org,
    List<OrganizationMemberItem> members,
    BrandTheme brand,
  ) {
    final pageAsync = ref.watch(
      auditLogPageProvider(
        (
          orgId: widget.orgId,
          action: _auditActionFilter,
          actorUserId: _auditActorUserId,
          days: null,
          page: _auditPage,
          size: 15,
        ),
      ),
    );
    return pageAsync.when(
      loading: () => const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader('Registro de Auditoría Inmutable'),
          AppCard(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Center(child: AppSpinner(size: 24)),
          ),
        ],
      ),
      error: (e, _) {
        if (e is UnauthenticatedException) return const SizedBox.shrink();
        final upgrade = parsePlanUpgradeError(e);
        if (upgrade != null) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeader('Registro de Auditoría Inmutable'),
              AppCard(
                key: const Key('audit_log_upgrade_card'),
                glow: AppTheme.warning,
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.workspace_premium_rounded, color: AppTheme.warning),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            upgrade.message,
                            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerRight,
                      child: ElevatedButton.icon(
                        onPressed: () => DefaultTabController.maybeOf(tabCtx)?.animateTo(3),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.warning,
                          foregroundColor: pickOnColor(AppTheme.warning),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        ),
                        icon: const Icon(Icons.upgrade_rounded, size: 15),
                        label: const Text('Desbloquear auditoría', style: TextStyle(fontSize: 12)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeader('Registro de Auditoría Inmutable'),
            AppCard(
              key: const Key('audit_log_error_card'),
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const Icon(Icons.cloud_off_rounded, color: AppTheme.error, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      apiErrorMessage(e),
                      style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                    ),
                  ),
                  TextButton(
                    key: const Key('audit_log_retry_btn'),
                    onPressed: () => ref.invalidate(auditLogPageProvider),
                    child: const Text('Recargar'),
                  ),
                ],
              ),
            ),
          ],
        );
      },
      data: (page) {
        final actorMap = <int, String>{};
        for (final m in members) {
          if (m.role == 'OWNER' || m.role == 'ADMIN' || m.role == 'COACH') {
            actorMap[m.userId] = m.displayName.isNotEmpty ? m.displayName : '@${m.username}';
          }
        }
        for (final entry in page.items) {
          final actorId = entry.actorUserId;
          if (actorId != null && !actorMap.containsKey(actorId)) {
            actorMap[actorId] =
                entry.actorName.isNotEmpty ? entry.actorName : 'Usuario #$actorId';
          }
        }
        final actorOptions = actorMap.entries.take(8).toList();

        return Column(
          key: const Key('audit_log_viewer_section'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader('Registro de Auditoría Inmutable (${page.totalElements})'),
            AppCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Acción', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final a in _kAuditActionFilters)
                        ChoiceChip(
                          key: Key('audit_filter_${a.$1 ?? 'ALL'}'),
                          label: Text(a.$2),
                          selected: _auditActionFilter == a.$1,
                          onSelected: (_) => setState(() {
                            _auditActionFilter = a.$1;
                            _auditPage = 0;
                          }),
                        ),
                    ],
                  ),
                  if (actorOptions.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    const Text('Actor', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ChoiceChip(
                          key: const Key('audit_actor_ALL'),
                          label: const Text('Todos los actores'),
                          selected: _auditActorUserId == null,
                          onSelected: (_) => setState(() {
                            _auditActorUserId = null;
                            _auditPage = 0;
                          }),
                        ),
                        for (final actor in actorOptions)
                          ChoiceChip(
                            key: Key('audit_actor_${actor.key}'),
                            label: Text(actor.value),
                            selected: _auditActorUserId == actor.key,
                            onSelected: (_) => setState(() {
                              _auditActorUserId = actor.key;
                              _auditPage = 0;
                            }),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        key: const Key('audit_export_csv_btn'),
                        onPressed: _exportingAudit
                            ? null
                            : () => _exportAuditLogs(tabCtx, org, brand, format: 'csv'),
                        icon: _exportingAudit
                            ? const AppSpinner(size: 14, strokeWidth: 2)
                            : const Icon(Icons.table_chart_rounded, size: 15, color: AppTheme.success),
                        label: const Text('Exportar CSV', style: TextStyle(fontSize: 12)),
                      ),
                      OutlinedButton.icon(
                        key: const Key('audit_export_json_btn'),
                        onPressed: _exportingAudit
                            ? null
                            : () => _exportAuditLogs(tabCtx, org, brand, format: 'json'),
                        icon: const Icon(Icons.data_object_rounded, size: 15, color: AppTheme.warning),
                        label: const Text('Exportar JSON', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (page.items.isEmpty)
                    const Text(
                      'No hay eventos de auditoría para este filtro.',
                      style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
                    )
                  else
                    for (final entry in page.items)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: _OpsTag(label: entry.action, color: brand.secondary),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    entry.actorName.isNotEmpty ? entry.actorName : 'Sistema',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                                  ),
                                ),
                                if (entry.createdAt != null)
                                  Text(
                                    DateFormat('dd/MM HH:mm').format(entry.createdAt!),
                                    style: const TextStyle(fontSize: 10.5, color: AppTheme.textMuted),
                                  ),
                              ],
                            ),
                            if (entry.targetType != null && entry.targetType!.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Objetivo: ${entry.targetType}'
                                '${entry.targetId != null ? ' #${entry.targetId}' : ''}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                            if (entry.summary.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                entry.summary,
                                style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                              ),
                            ],
                            if (entry.metadataJson != null &&
                                entry.metadataJson!.trim().isNotEmpty &&
                                entry.metadataJson!.trim() != '{}') ...[
                              const SizedBox(height: 4),
                              Text(
                                entry.metadataJson!.trim(),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontFamily: 'monospace',
                                  color: AppTheme.textMuted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                  if (page.totalPages > 1) ...[
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        OutlinedButton(
                          key: const Key('audit_prev_page_btn'),
                          onPressed:
                              page.page > 0 ? () => setState(() => _auditPage = page.page - 1) : null,
                          child: const Text('Anterior'),
                        ),
                        Text(
                          'Página ${page.page + 1} de ${page.totalPages}',
                          style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                        ),
                        OutlinedButton(
                          key: const Key('audit_next_page_btn'),
                          onPressed: page.page + 1 < page.totalPages
                              ? () => setState(() => _auditPage = page.page + 1)
                              : null,
                          child: const Text('Siguiente'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  // ------------------------------------------------------------------ TAB 4: SAAS LICENSE & WHITE-LABEL STUDIO

  Widget _buildSubscriptionTab(BuildContext tabCtx, B2bDashboard dash, BrandTheme brand) {
    final org = dash.organization;
    final canEdit = org.isAdmin;
    final plansAsync = canEdit ? ref.watch(clubPlansProvider) : null;
    final plans = (plansAsync?.valueOrNull != null && plansAsync!.valueOrNull!.isNotEmpty)
        ? plansAsync.valueOrNull!
        : _kFallbackPlans;
    final quotesAsync = canEdit ? ref.watch(orgQuotesProvider(widget.orgId)) : null;

    final memberSeatsUsed = dash.activeMemberSeats > 0 ? dash.activeMemberSeats : dash.totalMembers;
    final memberSeatsCap = dash.maxMemberSeats > 0 ? dash.maxMemberSeats : org.maxMembers;
    final staffSeatsUsed = dash.activeStaffSeats > 0 ? dash.activeStaffSeats : (org.staffCount ?? 1);
    final staffSeatsCap = dash.maxStaffSeats > 0 ? dash.maxStaffSeats : org.maxStaffSeats;

    return RefreshIndicator(
      color: brand.primary,
      backgroundColor: AppTheme.card,
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 48),
        children: [
        SizedBox(
          width: double.infinity,
          child: ResponsiveContainer.dashboard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppCard(
                  glow: brand.primary,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('LICENCIA ACTIVA CARVIGYM BUSINESS', style: AppTheme.label),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'PLAN ${org.subscriptionTier}',
                                style: AppTheme.display(30, color: brand.secondary),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              canEdit ? '${dash.saasPlanMonthlyEur.toStringAsFixed(0)} €/mes' : 'Plan activo',
                              style: AppTheme.display(26),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Ciclo: ${SpanishLabels.billingCycleLabel(org.billingCycle)} · Plan efectivo: ${SpanishLabels.subscriptionTierLabel(org.effectiveTier)}',
                        style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                      ),
                      if (org.isTrialActive && org.trialEndsAt != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: AppTheme.warning.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppTheme.warning),
                          ),
                          child: Text(
                            'Prueba gratuita ${SpanishLabels.subscriptionTierLabel(org.trialTier)} activa hasta ${DateFormat('dd/MM/yyyy').format(org.trialEndsAt!)}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.warning,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      _SeatBar(
                        label: 'Plazas ${SpanishLabels.memberPluralLabel(org.orgType).toLowerCase()}',
                        used: memberSeatsUsed,
                        max: memberSeatsCap,
                        color: brand.primary,
                      ),
                      const SizedBox(height: 8),
                      _SeatBar(
                        label: 'Asientos equipo / staff',
                        used: staffSeatsUsed,
                        max: staffSeatsCap,
                        color: brand.secondary,
                      ),
                    ],
                  ),
                ),

                if (!canEdit)
                  const AppCard(
                    padding: EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Icon(Icons.lock_outline_rounded, size: 18, color: AppTheme.textSecondary),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'La gestión de licencias, facturación, presupuestos y Marca Blanca corresponde exclusivamente a Dirección (Propietario / Admin).',
                            style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                          ),
                        ),
                      ],
                    ),
                  ),

                if (canEdit) ...[
                  const SectionHeader('Cambiar o ampliar licencia'),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ChoiceChip(
                          key: const Key('billing_cycle_monthly_chip'),
                          label: const Text('Mensual'),
                          selected: !_annualBilling,
                          onSelected: (_) => setState(() => _annualBilling = false),
                        ),
                        ChoiceChip(
                          key: const Key('billing_cycle_annual_chip'),
                          label: const Text('Anual -17%'),
                          selected: _annualBilling,
                          onSelected: (_) => setState(() => _annualBilling = true),
                        ),
                      ],
                    ),
                  ),
                  for (final plan in plans) ...[
                    Builder(
                      builder: (_) {
                        final isSameTier = org.subscriptionTier == plan.tier;
                        final desiredCycle = _annualBilling ? 'ANNUAL' : 'MONTHLY';
                        final cycleChanged = isSameTier &&
                            desiredCycle != org.billingCycle.toUpperCase();
                        return AppCard(
                          glow: isSameTier ? AppTheme.success : null,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${SpanishLabels.subscriptionTierLabel(plan.tier)} · ${(_annualBilling ? plan.annualPriceEur / 12 : plan.monthlyPriceEur).toStringAsFixed(0)} €/mes',
                                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          plan.tagline,
                                          style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  if (isSameTier && !cycleChanged)
                                    const Chip(label: Text('Actual'))
                                  else if (cycleChanged)
                                    ElevatedButton(
                                      key: Key('switch_billing_cycle_${plan.tier}'),
                                      onPressed: _busy ? null : () => _updateTier(tabCtx, plan.tier),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: brand.secondary,
                                        foregroundColor: pickOnColor(brand.secondary),
                                      ),
                                      child: Text(_annualBilling ? 'Cambiar a Anual' : 'Cambiar a Mensual'),
                                    )
                                  else
                                    ElevatedButton(
                                      onPressed: _busy ? null : () => _updateTier(tabCtx, plan.tier),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: brand.primary,
                                        foregroundColor: brand.onPrimary,
                                      ),
                                      child: const Text('Activar'),
                                    ),
                                ],
                              ),
                              if (_tierRank(plan.tier) > _tierRank(org.subscriptionTier) &&
                                  org.trialEndsAt == null &&
                                  !org.isTrialActive) ...[
                                const SizedBox(height: 8),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    onPressed: _busy ? null : () => _startTrial(tabCtx, plan.tier),
                                    icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                                    label: Text('Probar ${SpanishLabels.subscriptionTierLabel(plan.tier)} 14 días gratis'),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ],

                  const SizedBox(height: 4),
                  OutlinedButton.icon(
                    onPressed: () => _openOrgQuoteSheet(org, brand),
                    icon: const Icon(Icons.request_quote_rounded, size: 18),
                    label: const Text('Solicitar presupuesto Enterprise / Multi-Sede'),
                  ),
                  if (quotesAsync != null)
                    quotesAsync.when(
                      loading: () => const SizedBox.shrink(),
                      error: (_, __) => const SizedBox.shrink(),
                      data: (quotes) {
                        if (quotes.isEmpty) return const SizedBox.shrink();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SectionHeader('Solicitudes de presupuesto'),
                            for (final q in quotes.take(3))
                              AppCard(
                                padding: const EdgeInsets.all(12),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Plan ${SpanishLabels.subscriptionTierLabel(q.requestedTier)} · ${q.estimatedSeats} plazas',
                                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                          ),
                                          Text(
                                            '${q.estimatedMonthlyEur.toStringAsFixed(0)} €/mes · ${SpanishLabels.quoteStatusLabel(q.status)}',
                                            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        );
                      },
                    ),

                  // White-Label Branding Studio
                  const SectionHeader('White-Label Branding Studio'),
                  _WhiteLabelStudioCard(
                    org: org,
                    onSaved: () => _invalidateAllOrgProviders(),
                    onPlanUpgradeRequired: (info) => showPlanUpgradeDialog(tabCtx, info),
                  ),

                  // Multi-Site Manager
                  if (org.isChain || org.effectiveTier == 'ENTERPRISE') ...[
                    const SizedBox(height: 6),
                    _buildSitesOverviewSection(tabCtx, org, brand),
                  ],
                ],
              ],
            ),
          ),
        ),
      ],
      ),
    );
  }

  Widget _kpi(
    String label,
    double value,
    Color color, {
    String prefix = '',
    String suffix = '',
    int decimals = 0,
  }) =>
      Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: AppTheme.surface.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.label.copyWith(fontSize: 9),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: AnimatedCounter(
                  value: value,
                  prefix: prefix,
                  suffix: suffix,
                  decimals: decimals,
                  duration: const Duration(milliseconds: 420),
                  style: AppTheme.display(22, color: color),
                ),
              ),
            ],
          ),
        ),
      );
}
