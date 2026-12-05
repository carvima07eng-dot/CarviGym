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

class _SeatBar extends StatelessWidget {
  final String label;
  final int used;
  final int max;
  final Color color;
  const _SeatBar({required this.label, required this.used, required this.max, required this.color});

  @override
  Widget build(BuildContext context) {
    final pct = max <= 0 ? 0.0 : (used / max).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
            ),
            Text('$used / $max', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color)),
          ],
        ),
        const SizedBox(height: 4),
        AnimatedProgressBar(
          value: pct,
          height: 6,
          color: pct >= 0.9 ? AppTheme.error : color,
          trackColor: AppTheme.surface,
        ),
      ],
    );
  }
}

class _OpsTag extends StatelessWidget {
  final String label;
  final Color color;
  const _OpsTag({required this.label, required this.color});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color),
        ),
      );
}

// ------------------------------------------------------------------ WHITE-LABEL BRANDING STUDIO

class _WhiteLabelStudioCard extends ConsumerStatefulWidget {
  final OrganizationSummary org;
  final VoidCallback onSaved;
  final ValueChanged<PlanUpgradeInfo> onPlanUpgradeRequired;

  const _WhiteLabelStudioCard({
    required this.org,
    required this.onSaved,
    required this.onPlanUpgradeRequired,
  });

  @override
  ConsumerState<_WhiteLabelStudioCard> createState() => _WhiteLabelStudioCardState();
}

class _WhiteLabelStudioCardState extends ConsumerState<_WhiteLabelStudioCard> {
  late final TextEditingController _taglineCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _billingEmailCtrl;
  late final TextEditingController _deptsCtrl;
  late final TextEditingController _capCtrl;
  late final TextEditingController _feeCtrl;
  late final TextEditingController _lateCancelCtrl;
  late String _primaryHex;
  late String _secondaryHex;
  late bool _isPublicDirectory;
  late bool _requireApproval;
  late bool _allowSelfCheckIn;
  late bool _requireWaiverForAccess;
  bool _dirty = false;
  bool _saving = false;
  bool _uploadingLogo = false;
  String? _emailError;
  String? _capError;
  String? _feeError;
  String? _lateCancelError;
  String? _error;

  static const _swatches = ['#7C5CFF', '#00D9FF', '#22D39B', '#FF4D8D', '#FF8A00', '#FFC53D'];

  @override
  void initState() {
    super.initState();
    final o = widget.org;
    _taglineCtrl = TextEditingController(text: o.tagline ?? '');
    _descCtrl = TextEditingController(text: o.description ?? '');
    _billingEmailCtrl = TextEditingController(text: o.billingEmail ?? '');
    _deptsCtrl = TextEditingController(text: o.defaultDepartments ?? '');
    _capCtrl = TextEditingController(text: '${o.maxCapacity}');
    _feeCtrl = TextEditingController(text: o.monthlyFeeEur.toStringAsFixed(2));
    _lateCancelCtrl = TextEditingController(text: '${o.lateCancelHours}');
    _primaryHex = o.brandColor;
    _secondaryHex = o.secondaryColor;
    _isPublicDirectory = o.isPublicDirectory;
    _requireApproval = o.requireJoinApproval;
    _allowSelfCheckIn = o.allowSelfCheckIn;
    _requireWaiverForAccess = o.requireWaiverForAccess;
  }

  @override
  void didUpdateWidget(covariant _WhiteLabelStudioCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final switchedOrg = oldWidget.org.id != widget.org.id;
    final serverChanged = oldWidget.org.tagline != widget.org.tagline ||
        oldWidget.org.description != widget.org.description ||
        oldWidget.org.billingEmail != widget.org.billingEmail ||
        oldWidget.org.brandColor != widget.org.brandColor ||
        oldWidget.org.secondaryColor != widget.org.secondaryColor ||
        oldWidget.org.maxCapacity != widget.org.maxCapacity ||
        oldWidget.org.monthlyFeeEur != widget.org.monthlyFeeEur ||
        oldWidget.org.defaultDepartments != widget.org.defaultDepartments ||
        oldWidget.org.isPublicDirectory != widget.org.isPublicDirectory ||
        oldWidget.org.requireJoinApproval != widget.org.requireJoinApproval ||
        oldWidget.org.allowSelfCheckIn != widget.org.allowSelfCheckIn ||
        oldWidget.org.requireWaiverForAccess != widget.org.requireWaiverForAccess ||
        oldWidget.org.lateCancelHours != widget.org.lateCancelHours;
    if (switchedOrg || (serverChanged && !_dirty)) {
      final o = widget.org;
      _taglineCtrl.text = o.tagline ?? '';
      _descCtrl.text = o.description ?? '';
      _billingEmailCtrl.text = o.billingEmail ?? '';
      _deptsCtrl.text = o.defaultDepartments ?? '';
      _capCtrl.text = '${o.maxCapacity}';
      _feeCtrl.text = o.monthlyFeeEur.toStringAsFixed(2);
      _lateCancelCtrl.text = '${o.lateCancelHours}';
      _primaryHex = o.brandColor;
      _secondaryHex = o.secondaryColor;
      _isPublicDirectory = o.isPublicDirectory;
      _requireApproval = o.requireJoinApproval;
      _allowSelfCheckIn = o.allowSelfCheckIn;
      _requireWaiverForAccess = o.requireWaiverForAccess;
      _dirty = false;
      _emailError = null;
      _capError = null;
      _feeError = null;
      _lateCancelError = null;
      _error = null;
    }
  }

  @override
  void dispose() {
    _taglineCtrl.dispose();
    _descCtrl.dispose();
    _billingEmailCtrl.dispose();
    _deptsCtrl.dispose();
    _capCtrl.dispose();
    _feeCtrl.dispose();
    _lateCancelCtrl.dispose();
    super.dispose();
  }

  Future<void> _uploadLogo() async {
    if (_uploadingLogo) return;
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.gallery, maxWidth: 1024, imageQuality: 85);
      if (picked == null || !mounted) return;
      setState(() {
        _uploadingLogo = true;
        _error = null;
      });
      await ref.read(organizationRepositoryProvider).uploadLogo(widget.org.id, picked);
      if (!mounted) return;
      widget.onSaved();
      AppTheme.celebrate();
      showBrandedSnackBar(context, 'Logo corporativo actualizado', backgroundColor: AppTheme.success);
    } catch (e) {
      if (!mounted) return;
      final upgrade = parsePlanUpgradeError(e);
      if (upgrade != null) {
        widget.onPlanUpgradeRequired(upgrade);
      } else {
        setState(() => _error = apiErrorMessage(e));
      }
    } finally {
      if (mounted) setState(() => _uploadingLogo = false);
    }
  }

  static final _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  Future<void> _saveBrand() async {
    final email = _billingEmailCtrl.text.trim();
    final cap = int.tryParse(_capCtrl.text.trim());
    final fee = double.tryParse(_feeCtrl.text.trim().replaceAll(',', '.'));
    final lateCancel = int.tryParse(_lateCancelCtrl.text.trim());
    setState(() {
      _emailError = (email.isNotEmpty && !_emailRegex.hasMatch(email))
          ? 'Introduce un email de facturación válido'
          : null;
      _capError = (cap == null || cap < 5 || cap > 2000) ? 'Entre 5 y 2000' : null;
      _feeError = (fee == null || fee < 0 || fee > 5000) ? 'Entre 0 y 5000 €' : null;
      _lateCancelError = (lateCancel == null || lateCancel < 0 || lateCancel > 72)
          ? 'Entre 0 y 72 h'
          : null;
      _error = null;
    });
    if (_emailError != null || _capError != null || _feeError != null || _lateCancelError != null) {
      return;
    }
    setState(() => _saving = true);
    try {
      final depts = _deptsCtrl.text.trim();
      final hadDepts = (widget.org.defaultDepartments ?? '').trim().isNotEmpty;
      await ref.read(organizationRepositoryProvider).updateSubscription(
            widget.org.id,
            brandColor: _primaryHex,
            secondaryColor: _secondaryHex,
            tagline: _taglineCtrl.text.trim(),
            description: _descCtrl.text.trim(),
            billingEmail: email.isEmpty ? null : email,
            defaultDepartments: (depts.isNotEmpty || hadDepts) ? depts : null,
            maxCapacity: cap,
            monthlyFeeEur: fee,
            isPublicDirectory: _isPublicDirectory,
            requireJoinApproval: _requireApproval,
            allowSelfCheckIn: _allowSelfCheckIn,
            requireWaiverForAccess: _requireWaiverForAccess,
            lateCancelHours: lateCancel,
          );
      if (!mounted) return;
      _dirty = false;
      widget.onSaved();
      AppTheme.celebrate();
      showBrandedSnackBar(context, 'Identidad Marca Blanca guardada', backgroundColor: AppTheme.success);
    } catch (e) {
      if (!mounted) return;
      final upgrade = parsePlanUpgradeError(e);
      if (upgrade != null) {
        widget.onPlanUpgradeRequired(upgrade);
      } else {
        setState(() => _error = apiErrorMessage(e));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final previewBrand = BrandTheme.fromColors(
      primary: parseHexColor(_primaryHex),
      secondary: parseHexColor(_secondaryHex),
      isWhiteLabeled: true,
      clubName: widget.org.name,
      clubTagline: _taglineCtrl.text.trim(),
    );

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Live Brand Preview (scoped Theme so fallback ClubLogoAvatar reflects new swatches live)
          Theme(
            data: AppTheme.buildDarkTheme(brand: previewBrand),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: previewBrand.brandGradient,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  ClubLogoAvatar(
                    logoUrl: widget.org.logoUrl,
                    orgType: widget.org.orgType,
                    accentColor: previewBrand.onBrandGradient == AppTheme.background
                        ? AppTheme.background
                        : Colors.white.withValues(alpha: 0.2),
                    size: 46,
                    radius: 12,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.org.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.display(22, color: previewBrand.onBrandGradient),
                        ),
                        Text(
                          _taglineCtrl.text.trim().isNotEmpty
                              ? _taglineCtrl.text.trim()
                              : 'Vista previa en vivo de tu marca',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: previewBrand.onBrandGradient.withValues(alpha: 0.85),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Upload Logo Row
          OutlinedButton.icon(
            onPressed: _uploadingLogo ? null : _uploadLogo,
            icon: _uploadingLogo
                ? const AppSpinner(size: 16, strokeWidth: 2)
                : const Icon(Icons.upload_file_rounded, size: 18),
            label: Text(_uploadingLogo ? 'Subiendo logo...' : 'Subir logo del club (PNG/JPG)'),
          ),
          const SizedBox(height: 12),

          const Text('Color primario de marca', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          const SizedBox(height: 8),
          _buildSwatches(_primaryHex, (hex) => setState(() {
            _primaryHex = hex;
            _dirty = true;
          })),
          const SizedBox(height: 12),
          const Text('Color secundario / acento', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          const SizedBox(height: 8),
          _buildSwatches(_secondaryHex, (hex) => setState(() {
            _secondaryHex = hex;
            _dirty = true;
          })),
          const SizedBox(height: 12),

          TextField(
            controller: _taglineCtrl,
            onChanged: (_) => setState(() => _dirty = true),
            decoration: const InputDecoration(
              labelText: 'Eslogan / Tagline',
              hintText: 'Ej: Fuerza real con IA en cada serie',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _descCtrl,
            maxLines: 2,
            onChanged: (_) => _dirty = true,
            decoration: const InputDecoration(labelText: 'Descripción pública'),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('wl_billing_email_field'),
            controller: _billingEmailCtrl,
            keyboardType: TextInputType.emailAddress,
            onChanged: (_) {
              _dirty = true;
              if (_emailError != null) setState(() => _emailError = null);
            },
            decoration: InputDecoration(
              labelText: 'Email de facturación',
              hintText: 'facturacion@tuclub.com',
              errorText: _emailError,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('wl_default_depts_field'),
            controller: _deptsCtrl,
            onChanged: (_) => _dirty = true,
            decoration: const InputDecoration(
              labelText: 'Departamentos / Áreas por defecto (separados por coma)',
              hintText: 'Ingeniería, Producto, Ventas, RRHH',
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _capCtrl,
                  keyboardType: TextInputType.number,
                  onChanged: (_) {
                    _dirty = true;
                    if (_capError != null) setState(() => _capError = null);
                  },
                  decoration: InputDecoration(labelText: 'Aforo máx.', errorText: _capError),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _feeCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) {
                    _dirty = true;
                    if (_feeError != null) setState(() => _feeError = null);
                  },
                  decoration: InputDecoration(labelText: 'Cuota base €/mes', errorText: _feeError),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: const Key('wl_late_cancel_field'),
                  controller: _lateCancelCtrl,
                  keyboardType: TextInputType.number,
                  onChanged: (_) {
                    _dirty = true;
                    if (_lateCancelError != null) setState(() => _lateCancelError = null);
                  },
                  decoration: InputDecoration(
                    labelText: 'Cancel. (h)',
                    errorText: _lateCancelError,
                  ),
                ),
              ),
            ],
          ),
          Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                SwitchListTile(
                  key: const Key('wl_public_directory_switch'),
                  contentPadding: EdgeInsets.zero,
                  value: _isPublicDirectory,
                  onChanged: (v) => setState(() {
                    _isPublicDirectory = v;
                    _dirty = true;
                  }),
                  title: const Text('Visible en el directorio público', style: TextStyle(fontSize: 13)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _requireApproval,
                  onChanged: (v) => setState(() {
                    _requireApproval = v;
                    _dirty = true;
                  }),
                  title: const Text('Aprobar manualmente nuevos miembros', style: TextStyle(fontSize: 13)),
                ),
                SwitchListTile(
                  key: const Key('wl_allow_self_checkin_switch'),
                  contentPadding: EdgeInsets.zero,
                  value: _allowSelfCheckIn,
                  onChanged: (v) => setState(() {
                    _allowSelfCheckIn = v;
                    _dirty = true;
                  }),
                  title: const Text('Permitir auto check-in desde la app', style: TextStyle(fontSize: 13)),
                ),
                SwitchListTile(
                  key: const Key('wl_require_waiver_switch'),
                  contentPadding: EdgeInsets.zero,
                  value: _requireWaiverForAccess,
                  onChanged: (v) => setState(() {
                    _requireWaiverForAccess = v;
                    _dirty = true;
                  }),
                  title: const Text('Exigir Waiver & PAR-Q+ para entrar', style: TextStyle(fontSize: 13)),
                ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 6),
            Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
          ],
          const SizedBox(height: 10),
          GradientButton(
            key: const Key('wl_save_btn'),
            label: 'Guardar identidad Marca Blanca',
            icon: Icons.palette_rounded,
            loading: _saving,
            onPressed: _saving ? null : _saveBrand,
          ),
        ],
      ),
    );
  }

  Widget _buildSwatches(String selectedHex, ValueChanged<String> onSelect) => Wrap(
        spacing: 10,
        runSpacing: 8,
        children: _swatches.map((hex) {
          final color = parseHexColor(hex);
          final selected = selectedHex.toUpperCase() == hex.toUpperCase();
          return GestureDetector(
            onTap: () => onSelect(hex),
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? Colors.white : Colors.white.withValues(alpha: 0.15),
                  width: selected ? 2.5 : 1,
                ),
              ),
              child: selected ? Icon(Icons.check, color: pickOnColor(color), size: 17) : null,
            ),
          );
        }).toList(),
      );
}

// ------------------------------------------------------------------ TAB 2 (CORPORATE): HR WELLBEING & ROI

class _CorporateHrTab extends ConsumerStatefulWidget {
  final int orgId;
  final B2bDashboard dash;
  final BrandTheme brand;
  final ValueChanged<PlanUpgradeInfo> onPlanUpgrade;
  final VoidCallback onExport;
  final ValueChanged<OrganizationMemberItem> onManageMember;
  final ValueChanged<OrganizationMemberItem> onApproveMember;

  const _CorporateHrTab({
    required this.orgId,
    required this.dash,
    required this.brand,
    required this.onPlanUpgrade,
    required this.onExport,
    required this.onManageMember,
    required this.onApproveMember,
  });

  @override
  ConsumerState<_CorporateHrTab> createState() => _CorporateHrTabState();
}

class _CorporateHrTabState extends ConsumerState<_CorporateHrTab> {
  final _dirSearchCtrl = TextEditingController();
  double? _dailyCostOverride;
  double? _baselineDaysOverride;
  bool _savingRoi = false;
  bool _showDirectory = false;
  String _dirSearch = '';
  String _dirFilter = 'ALL'; // ALL | PENDING | ACTIVE | STAFF

  @override
  void dispose() {
    _dirSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveHrAssumptions(HrDashboard hr) async {
    if (_savingRoi) return;
    setState(() => _savingRoi = true);
    try {
      await ref.read(organizationRepositoryProvider).updateHrSettings(
            widget.orgId,
            hrDailyAbsenteeismCostEur: _dailyCostOverride ?? hr.roi?.dailyAbsenteeismCostEur ?? 180.0,
            hrBaselineAbsenteeismDays:
                _baselineDaysOverride ?? hr.roi?.baselineAbsenteeismDaysPerEmployee ?? 9.5,
          );
      if (!mounted) return;
      ref.invalidate(hrDashboardProvider(widget.orgId));
      AppTheme.celebrate();
      showBrandedSnackBar(context, 'Supuestos ROI RRHH guardados', backgroundColor: AppTheme.success);
    } catch (e) {
      if (!mounted) return;
      final upgrade = parsePlanUpgradeError(e);
      if (upgrade != null) {
        widget.onPlanUpgrade(upgrade);
      } else {
        showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
      }
    } finally {
      if (mounted) setState(() => _savingRoi = false);
    }
  }

  Future<void> _openCreateChallengeSheet() async {
    final created = await showObsidianSheet<bool>(
      context: context,
      scopedBrand: widget.brand,
      builder: (_) => _CreateOrgChallengeSheet(
        orgId: widget.orgId,
        onPlanUpgradeRequired: widget.onPlanUpgrade,
      ),
    );
    if (created == true && mounted) {
      ref.invalidate(orgChallengesProvider(widget.orgId));
      AppTheme.celebrate();
      showBrandedSnackBar(context, 'Reto corporativo lanzado', backgroundColor: AppTheme.success);
    }
  }

  Widget _buildSubViewToggleBar() {
    final pendingCount =
        widget.dash.members.where((m) => m.membershipStatus == 'PENDING').length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 2),
      child: SizedBox(
        width: double.infinity,
        child: ResponsiveContainer.dashboard(
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ChoiceChip(
                key: const Key('hr_analytics_subview_chip'),
                avatar: const Icon(Icons.health_and_safety_rounded, size: 15),
                label: const Text('Analítica RRHH'),
                selected: !_showDirectory,
                onSelected: (_) => setState(() => _showDirectory = false),
              ),
              ChoiceChip(
                key: const Key('hr_directory_subview_chip'),
                avatar: const Icon(Icons.groups_rounded, size: 15),
                label: Text(
                  pendingCount > 0
                      ? 'Directorio y Roles (${widget.dash.members.length} · $pendingCount pend.)'
                      : 'Directorio y Roles (${widget.dash.members.length})',
                ),
                selected: _showDirectory,
                onSelected: (_) => setState(() => _showDirectory = true),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDirectoryView() {
    final org = widget.dash.organization;
    final myUserId = ref.watch(currentUserIdProvider);
    final q = _dirSearch.trim().toLowerCase();
    final pendingCount =
        widget.dash.members.where((m) => m.membershipStatus == 'PENDING').length;

    final filtered = widget.dash.members.where((m) {
      if (_dirFilter == 'PENDING' && m.membershipStatus != 'PENDING') return false;
      if (_dirFilter == 'ACTIVE' && m.membershipStatus != 'ACTIVE') return false;
      if (_dirFilter == 'STAFF' &&
          m.role != 'OWNER' &&
          m.role != 'ADMIN' &&
          m.role != 'COACH') {
        return false;
      }
      if (q.isEmpty) return true;
      return m.displayName.toLowerCase().contains(q) ||
          m.username.toLowerCase().contains(q) ||
          (m.department?.toLowerCase().contains(q) ?? false);
    }).toList();

    return RefreshIndicator(
      color: widget.brand.primary,
      backgroundColor: AppTheme.card,
      onRefresh: () async {
        try {
          ref.invalidate(b2bDashboardProvider(widget.orgId));
          ref.invalidate(hrDashboardProvider(widget.orgId));
          await ref
              .read(b2bDashboardProvider(widget.orgId).future)
              .then<void>((_) {}, onError: (_) {});
        } catch (_) {}
      },
      child: ListView(
        key: const Key('hr_directory_list'),
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 48),
        children: [
        SizedBox(
          width: double.infinity,
          child: ResponsiveContainer.dashboard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _dirSearchCtrl,
                  onChanged: (v) => setState(() => _dirSearch = v),
                  decoration: InputDecoration(
                    hintText: 'Buscar empleado por nombre, @usuario o departamento...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 19),
                    suffixIcon: _dirSearch.isNotEmpty
                        ? IconButton(
                            tooltip: 'Limpiar búsqueda',
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () {
                              _dirSearchCtrl.clear();
                              setState(() => _dirSearch = '');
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
                      ('ALL', 'Todos (${widget.dash.members.length})'),
                      ('PENDING', 'Pendientes ($pendingCount)'),
                      ('ACTIVE', 'Activos'),
                      ('STAFF', 'Equipo / RRHH'),
                    ])
                      ChoiceChip(
                        key: Key('hr_dir_filter_${f.$1}'),
                        label: Text(f.$2),
                        selected: _dirFilter == f.$1,
                        onSelected: (_) => setState(() => _dirFilter = f.$1),
                      ),
                  ],
                ),
                SectionHeader('Empleados y Roles (${filtered.length})'),
                if (filtered.isEmpty)
                  const AppCard(
                    child: Text(
                      'No hay empleados que coincidan con este filtro.',
                      style: TextStyle(color: AppTheme.textSecondary),
                    ),
                  )
                else
                  for (final m in filtered) ...[
                    Builder(
                      builder: (ctx) {
                        final isSelf = myUserId == m.userId;
                        final canManage = _canEditMember(org, m, isSelf);
                        return AppCard(
                          padding: const EdgeInsets.all(14),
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
                                          '${m.displayName} (@${m.username})',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${SpanishLabels.roleLabel(m.role, orgType: org.orgType)} · '
                                          '${SpanishLabels.membershipStatusLabel(m.membershipStatus)}'
                                          '${m.department?.isNotEmpty == true ? ' · ${m.department}' : ' · Sin departamento'}',
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: AppTheme.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  _OpsTag(
                                    label: SpanishLabels.membershipStatusLabel(m.membershipStatus),
                                    color: SpanishLabels.membershipStatusColor(m.membershipStatus),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  if (m.membershipStatus == 'PENDING' && org.isAdmin)
                                    ElevatedButton.icon(
                                      key: Key('hr_approve_member_${m.userId}'),
                                      onPressed: () => widget.onApproveMember(m),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppTheme.success,
                                        foregroundColor: pickOnColor(AppTheme.success),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                      ),
                                      icon: const Icon(Icons.check_circle_rounded, size: 15),
                                      label: const Text('Aprobar', style: TextStyle(fontSize: 12)),
                                    ),
                                  OutlinedButton.icon(
                                    onPressed: () =>
                                        context.push('/club/${org.id}/coaching/client/${m.userId}'),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                    ),
                                    icon: Icon(
                                      Icons.person_search_rounded,
                                      size: 15,
                                      color: widget.brand.secondary,
                                    ),
                                    label: const Text('Dossier 360°', style: TextStyle(fontSize: 12)),
                                  ),
                                  if (canManage)
                                    OutlinedButton.icon(
                                      key: Key('hr_manage_member_${m.userId}'),
                                      onPressed: () => widget.onManageMember(m),
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                      ),
                                      icon: const Icon(Icons.manage_accounts_rounded, size: 15),
                                      label: const Text(
                                        'Rol / Depto',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
              ],
            ),
          ),
        ),
      ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final challengesAsync = ref.watch(orgChallengesProvider(widget.orgId));

    if (_showDirectory) {
      return Column(
        children: [
          _buildSubViewToggleBar(),
          Expanded(child: _buildDirectoryView()),
        ],
      );
    }

    // RBAC: Corporate COACHes cannot call admin-only /hr-dashboard; show clean department & challenges view.
    if (!widget.dash.organization.isAdmin) {
      return Column(
        children: [
          _buildSubViewToggleBar(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 48),
              children: [
                SizedBox(
                  width: double.infinity,
                  child: ResponsiveContainer.dashboard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const AppCard(
                          glow: AppTheme.success,
                          padding: EdgeInsets.all(14),
                          child: Row(
                            children: [
                              Icon(Icons.verified_user_rounded, color: AppTheme.success, size: 22),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'RGPD RRHH: las métricas agregadas de sueño, estrés y ROI económico están reservadas a Dirección / RRHH. Como entrenador puedes gestionar retos corporativos y participación.',
                                  style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (widget.dash.departments.isNotEmpty) ...[
                          SectionHeader('Participación por Departamentos (${widget.dash.departments.length})'),
                          for (final d in widget.dash.departments)
                            AppCard(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(d.department, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  ),
                                  Text(
                                    '${d.activeMembers}/${d.members} activos (${d.participationPct.toStringAsFixed(0)}%)',
                                    style: const TextStyle(fontSize: 12, color: AppTheme.success, fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                        ],
                        SectionHeader(
                          'Retos Corporativos',
                          action: '+ Crear reto',
                          onAction: _openCreateChallengeSheet,
                        ),
                        challengesAsync.when(
                          loading: () => const SizedBox.shrink(),
                          error: (_, __) => const SizedBox.shrink(),
                          data: (challenges) => challenges.isEmpty
                              ? const AppCard(
                                  child: Text(
                                    'Lanza un reto por departamentos de pasos, check-ins o entrenamientos.',
                                    style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
                                  ),
                                )
                              : Column(
                                  children: [
                                    for (final c in challenges)
                                      AppCard(
                                        padding: const EdgeInsets.all(14),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(c.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                                                  Text(
                                                    '${c.isDepartmentTeamMode ? 'Equipos por departamento' : 'Individual'} · ${c.participantCount} participantes',
                                                    style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            if (c.rewardXp != null)
                                              Text('+${c.rewardXp} XP',
                                                  style: TextStyle(
                                                      fontWeight: FontWeight.w700, color: widget.brand.secondary)),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final hrAsync = ref.watch(hrDashboardProvider(widget.orgId));

    return Column(
      children: [
        _buildSubViewToggleBar(),
        Expanded(
          child: hrAsync.when(
            loading: () => const ClubSkeleton(),
            error: (e, _) {
              final upgrade = parsePlanUpgradeError(e);
              if (upgrade != null) {
                return PlanUpgradeGateCard(
                  info: upgrade,
                  title: 'Analítica RRHH Enterprise',
                  onUpgradeTap: () => widget.onPlanUpgrade(upgrade),
                );
              }
              return ErrorState(
                apiErrorMessage(e),
                onRetry: () => ref.invalidate(hrDashboardProvider(widget.orgId)),
              );
            },
            data: (hr) {
              final covered = hr.roi?.coveredEmployees ?? hr.totalEmployees;
              final dailyCost = _dailyCostOverride ?? hr.roi?.dailyAbsenteeismCostEur ?? 180.0;
              final baselineDays = _baselineDaysOverride ?? hr.roi?.baselineAbsenteeismDaysPerEmployee ?? 9.5;
              final reductionPct = hr.roi?.estimatedAbsenteeismReductionPct ?? 18.0;
              final annualDaysSaved = covered * baselineDays * (reductionPct / 100.0);
              final annualSavings = annualDaysSaved * dailyCost;
              final platformCost = hr.roi?.annualPlatformCostEur ?? (widget.dash.saasPlanMonthlyEur * 12);
              final netAnnualValue = annualSavings - platformCost;
              final roiMult = platformCost > 0 ? (annualSavings / platformCost) : 0.0;

              return RefreshIndicator(
                color: widget.brand.primary,
                backgroundColor: AppTheme.card,
                onRefresh: () async {
                  try {
                    ref.invalidate(hrDashboardProvider(widget.orgId));
                    await ref
                        .read(hrDashboardProvider(widget.orgId).future)
                        .then<void>((_) {}, onError: (_) {});
                  } catch (_) {}
                },
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 48),
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: ResponsiveContainer.dashboard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // GDPR k-Anonymity Compliance Banner
                            AppCard(
                              glow: AppTheme.success,
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                children: [
                                  const Icon(Icons.verified_user_rounded, color: AppTheme.success, size: 24),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'PRIVACIDAD RGPD · k ≥ ${hr.kAnonymityThreshold} ANONIMATO',
                                          style: AppTheme.label.copyWith(color: AppTheme.success),
                                        ),
                                        Text(
                                          hr.orgWellbeingSuppressed
                                              ? (hr.orgSuppressionReason ??
                                                  'Se requieren al menos ${hr.kAnonymityThreshold} empleados con consentimiento activo para mostrar promedios de bienestar.')
                                              : '${hr.optedInEmployees}/${hr.totalEmployees} empleados con consentimiento activo (${hr.optInRatePct.toStringAsFixed(0)}%)',
                                          style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),

                    // Executive HR Wellbeing KPIs
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _HrStatBox(
                              label: 'PARTICIPACIÓN',
                              value: '${hr.activeParticipationPct.toStringAsFixed(0)}%',
                              sub: '${hr.activeEmployees14d}/${hr.totalEmployees} activos',
                              color: AppTheme.success,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _HrStatBox(
                              label: 'READINESS',
                              value: hr.orgWellbeingSuppressed || hr.avgReadinessScore == null
                                  ? 'Protegido'
                                  : '${hr.avgReadinessScore!.toStringAsFixed(0)}/100',
                              sub: hr.avgSleepHours != null
                                  ? 'Sueño ${hr.avgSleepHours!.toStringAsFixed(1)}h'
                                  : 'k ≥ ${hr.kAnonymityThreshold}',
                              color: widget.brand.secondary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _HrStatBox(
                              label: 'RIESGO BURNOUT',
                              value: hr.orgWellbeingSuppressed || hr.burnoutRiskPct == null
                                  ? 'Protegido'
                                  : '${hr.burnoutRiskPct!.toStringAsFixed(0)}%',
                              sub: '${hr.avgDailySteps.toStringAsFixed(0)} pasos/d',
                              color: (hr.burnoutRiskPct ?? 0) >= 25 ? AppTheme.error : AppTheme.warning,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Interactive HR ROI Simulator
                    const SectionHeader('Simulador ROI de Bienestar y Absentismo'),
                    AppCard(
                      glow: widget.brand.primary,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Text('Coste diario absentismo (€)',
                                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                              ),
                              Text('${dailyCost.toStringAsFixed(0)} €',
                                  style: AppTheme.display(20, color: widget.brand.secondary)),
                            ],
                          ),
                          Slider(
                            value: dailyCost.clamp(80, 500),
                            min: 80,
                            max: 500,
                            divisions: 42,
                            onChanged: (v) => setState(() => _dailyCostOverride = v),
                          ),
                          Row(
                            children: [
                              const Expanded(
                                child: Text('Días de baja base / empleado / año',
                                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                              ),
                              Text(baselineDays.toStringAsFixed(1),
                                  style: AppTheme.display(20, color: widget.brand.primary)),
                            ],
                          ),
                          Slider(
                            value: baselineDays.clamp(3.0, 20.0),
                            min: 3.0,
                            max: 20.0,
                            divisions: 34,
                            onChanged: (v) => setState(() => _baselineDaysOverride = v),
                          ),
                          const Divider(height: 16),
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: _HrStatBox(
                                    label: 'VALOR NETO ANUAL',
                                    value: '${netAnnualValue >= 0 ? '+' : ''}${netAnnualValue.toStringAsFixed(0)} €',
                                    sub: '${annualDaysSaved.toStringAsFixed(0)} días ahorrados/año',
                                    color: AppTheme.success,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _HrStatBox(
                                    label: 'RETORNO RRHH',
                                    value: '${roiMult.toStringAsFixed(2)}x ROI',
                                    sub: 'Coste anual ${platformCost.toStringAsFixed(0)} €',
                                    color: widget.brand.secondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (widget.dash.organization.isAdmin)
                                ElevatedButton.icon(
                                  onPressed: _savingRoi ? null : () => _saveHrAssumptions(hr),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: widget.brand.primary,
                                    foregroundColor: widget.brand.onPrimary,
                                  ),
                                  icon: const Icon(Icons.save_rounded, size: 16),
                                  label: Text(_savingRoi ? 'Guardando...' : 'Guardar supuestos RRHH'),
                                ),
                              OutlinedButton.icon(
                                onPressed: widget.onExport,
                                icon: const Icon(Icons.download_rounded, size: 16),
                                label: const Text('Exportar informe RRHH'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    // Department Wellbeing Breakdown
                    SectionHeader('Desglose por Departamentos (${hr.departments.length})'),
                    if (hr.departments.isEmpty)
                      const AppCard(
                        child: Text('Aún no hay empleados asignados a departamentos.',
                            style: TextStyle(color: AppTheme.textSecondary)),
                      )
                    else
                      for (final d in hr.departments)
                        AppCard(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(d.department,
                                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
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
                                color: widget.brand.primary,
                                trackColor: AppTheme.surface,
                              ),
                              const SizedBox(height: 6),
                              if (d.suppressed)
                                Row(
                                  children: [
                                    const Icon(Icons.lock_outline_rounded, size: 14, color: AppTheme.warning),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        'Métricas de bienestar protegidas por RGPD (k<${hr.kAnonymityThreshold} con consentimiento)',
                                        style: const TextStyle(fontSize: 11.5, color: AppTheme.warning),
                                      ),
                                    ),
                                  ],
                                )
                              else
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 4,
                                  children: [
                                    Text(
                                      'Readiness: ${d.avgReadinessScore?.toStringAsFixed(0) ?? '--'}',
                                      style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                                    ),
                                    Text(
                                      'Sueño: ${d.avgSleepHours?.toStringAsFixed(1) ?? '--'} h',
                                      style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                                    ),
                                    Text(
                                      'Burnout: ${d.burnoutRiskPct?.toStringAsFixed(0) ?? '--'}%',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: (d.burnoutRiskPct ?? 0) >= 25
                                            ? AppTheme.error
                                            : AppTheme.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),

                    // Corporate Challenges Management
                    SectionHeader(
                      'Retos Corporativos',
                      action: widget.dash.organization.isStaff ? '+ Crear reto' : null,
                      onAction: widget.dash.organization.isStaff ? _openCreateChallengeSheet : null,
                    ),
                    challengesAsync.when(
                      loading: () => const SizedBox.shrink(),
                      error: (_, __) => const SizedBox.shrink(),
                      data: (challenges) => challenges.isEmpty
                          ? const AppCard(
                              child: Text('Lanza un reto por departamentos de pasos, check-ins o entrenamientos.',
                                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5)),
                            )
                          : Column(
                              children: [
                                for (final c in challenges)
                                  AppCard(
                                    padding: const EdgeInsets.all(14),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(c.title,
                                                  style: const TextStyle(fontWeight: FontWeight.w700)),
                                              Text(
                                                '${c.isDepartmentTeamMode ? 'Equipos por departamento' : 'Individual'} · ${c.participantCount} participantes',
                                                style: const TextStyle(
                                                    fontSize: 11.5, color: AppTheme.textSecondary),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (c.rewardXp != null)
                                          Text('+${c.rewardXp} XP',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  color: widget.brand.secondary)),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
                    ),
            ],
          ),
        );
      },
    ),
        ),
      ],
    );
  }
}

class _HrStatBox extends StatelessWidget {
  final String label;
  final String value;
  final String sub;
  final Color color;
  const _HrStatBox({required this.label, required this.value, required this.sub, required this.color});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.label.copyWith(fontSize: 9)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, maxLines: 1, style: AppTheme.display(22, color: color)),
            ),
            const SizedBox(height: 2),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10.5, color: AppTheme.textSecondary)),
          ],
        ),
      );
}

// ------------------------------------------------------------------ TAB 5: COACHING CRM (DEDICATED CONSUMERWIDGET)

class _CoachingCrmTab extends ConsumerStatefulWidget {
  final int orgId;
  final OrganizationSummary org;
  final List<OrganizationMemberItem> members;
  final BrandTheme brand;
  final ValueChanged<PlanUpgradeInfo> onPlanUpgrade;

  const _CoachingCrmTab({
    required this.orgId,
    required this.org,
    required this.members,
    required this.brand,
    required this.onPlanUpgrade,
  });

  @override
  ConsumerState<_CoachingCrmTab> createState() => _CoachingCrmTabState();
}

class _CoachingCrmTabState extends ConsumerState<_CoachingCrmTab> {
  final _searchCtrl = TextEditingController();
  String _filter = 'ALL'; // ALL | MY_CLIENTS | UNASSIGNED | AT_RISK
  int? _coachFilterId;
  String _search = '';
  bool _busy = false;

  CoachingRosterParams get _rosterParams => (
        orgId: widget.orgId,
        coachUserId: _coachFilterId,
        filter: _filter == 'ALL' ? null : _filter,
        search: _search.trim().isEmpty ? null : _search.trim(),
      );

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _refreshCrm() {
    if (!mounted) return;
    ref.invalidate(coachingRosterProvider);
    if (widget.org.isAdmin) {
      ref.invalidate(coachingAnalyticsProvider(widget.orgId));
      ref.invalidate(ptRevenueForecastProvider(widget.orgId));
    }
    ref.invalidate(coachingTemplatesProvider(widget.orgId));
    ref.invalidate(ptPacksProvider);
    ref.invalidate(b2bDashboardProvider(widget.orgId));
  }

  Future<void> _openCreateTemplateSheet() async {
    final created = await showObsidianSheet<Routine>(
      context: context,
      scopedBrand: widget.brand,
      builder: (_) => _CreateTemplateSheet(
        orgId: widget.orgId,
        onPlanUpgradeRequired: widget.onPlanUpgrade,
      ),
    );
    if (created != null && mounted) {
      ref.invalidate(coachingTemplatesProvider(widget.orgId));
      AppTheme.celebrate();
      showBrandedSnackBar(context, 'Plantilla "${created.name}" creada', backgroundColor: AppTheme.success);
    }
  }

  Future<void> _openQuickNudge(ClientRosterCard client) async {
    final sent = await showObsidianSheet<bool>(
      context: context,
      scopedBrand: widget.brand,
      builder: (_) => _CrmQuickNudgeSheet(
        orgId: widget.orgId,
        clientUserId: client.userId,
        clientName: client.name,
      ),
    );
    if (sent == true && mounted) {
      _refreshCrm();
      AppTheme.celebrate();
      showBrandedSnackBar(context, 'Nudge enviado a ${client.name}', backgroundColor: AppTheme.success);
    }
  }

  Future<void> _openAssignRoutine(ClientRosterCard client) async {
    final assigned = await showObsidianSheet<Routine>(
      context: context,
      scopedBrand: widget.brand,
      builder: (_) => _AssignRoutineSheet(
        orgId: widget.orgId,
        memberUserId: client.userId,
        memberName: client.name,
      ),
    );
    if (assigned != null && mounted) {
      _refreshCrm();
      AppTheme.celebrate();
      showBrandedSnackBar(
        context,
        'Rutina "${assigned.name}" asignada a ${client.name}',
        backgroundColor: AppTheme.success,
      );
    }
  }

  Future<void> _openAssignCoachSheet(ClientRosterCard client, List<CoachSummary> coaches) async {
    final myUid = ref.read(currentUserIdProvider);
    final canUnassign = widget.org.isAdmin || client.assignedCoachUserId == myUid;
    final eligibleCoaches = coaches.where((c) {
      if (widget.org.isAdmin) return true;
      return c.userId == myUid && (client.assignedCoachUserId == null || client.assignedCoachUserId == myUid);
    }).toList();

    final selectedCoachId = await showObsidianSheet<int?>(
      context: context,
      scopedBrand: widget.brand,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Asignar entrenador · ${client.name}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              if (canUnassign)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.person_off_rounded, color: AppTheme.textSecondary),
                  title: const Text('Sin entrenador asignado'),
                  onTap: () => Navigator.pop(ctx, -1),
                ),
              for (final c in eligibleCoaches)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: AvatarWidget(imageUrl: c.profileImageUrl, name: c.name, radius: 18),
                  title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    '${c.specialty ?? SpanishLabels.roleLabel(c.role)} · ${c.assignedClients}/${c.capacity} clientes',
                  ),
                  trailing: client.assignedCoachUserId == c.userId
                      ? const Icon(Icons.check_circle_rounded, color: AppTheme.success)
                      : null,
                  onTap: () => Navigator.pop(ctx, c.userId),
                ),
            ],
          ),
        ),
      ),
    );
    if (selectedCoachId == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(coachingRepositoryProvider).assignCoach(
            widget.orgId,
            client.userId,
            coachUserId: selectedCoachId == -1 ? null : selectedCoachId,
          );
      if (!mounted) return;
      _refreshCrm();
      showBrandedSnackBar(context, 'Entrenador actualizado para ${client.name}',
          backgroundColor: AppTheme.success);
    } catch (e) {
      if (!mounted) return;
      final upgrade = parsePlanUpgradeError(e);
      if (upgrade != null) {
        widget.onPlanUpgrade(upgrade);
      } else {
        showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openEditCoachProfile({
    required int coachUserId,
    required String coachName,
    String? specialty,
    required int capacity,
  }) async {
    final saved = await showObsidianSheet<bool>(
      context: context,
      scopedBrand: widget.brand,
      builder: (_) => _EditCoachProfileSheet(
        orgId: widget.orgId,
        coachUserId: coachUserId,
        coachName: coachName,
        initialSpecialty: specialty,
        initialCapacity: capacity,
      ),
    );
    if (saved == true && mounted) {
      _refreshCrm();
      showBrandedSnackBar(context, 'Perfil de entrenador actualizado', backgroundColor: AppTheme.success);
    }
  }

  Future<void> _openCreatePtPackSheet() async {
    final created = await showObsidianSheet<PtSessionPack>(
      context: context,
      scopedBrand: widget.brand,
      builder: (_) => _CreatePtPackSheet(
        orgId: widget.orgId,
        members: widget.members,
      ),
    );
    if (created != null && mounted) {
      _refreshCrm();
      AppTheme.celebrate();
      showBrandedSnackBar(
        context,
        'Bono "${created.packName}" (${created.totalCredits} sesiones) creado para ${created.memberName}',
        backgroundColor: AppTheme.success,
      );
    }
  }

  Future<void> _consumePtCredit(PtSessionPack pack) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final updated = await ref.read(organizationRepositoryProvider).consumePtCredits(
            widget.orgId,
            pack.id,
            credits: 1,
            reason: 'Sesión PT impartida',
          );
      if (!mounted) return;
      _refreshCrm();
      AppTheme.impact();
      showBrandedSnackBar(
        context,
        'Sesión consumida · Restan ${updated.remainingCredits}/${updated.totalCredits} en ${updated.packName}',
        backgroundColor: updated.isLowBalance ? AppTheme.warning : AppTheme.success,
      );
    } catch (e) {
      if (!mounted) return;
      showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openAdjustPtPackSheet(PtSessionPack pack) async {
    final updated = await showObsidianSheet<PtSessionPack>(
      context: context,
      scopedBrand: widget.brand,
      builder: (_) => _AdjustPtPackSheet(orgId: widget.orgId, pack: pack),
    );
    if (updated != null && mounted) {
      _refreshCrm();
      AppTheme.celebrate();
      showBrandedSnackBar(
        context,
        'Bono "${updated.packName}" ajustado · Saldo: ${updated.remainingCredits} sesiones',
        backgroundColor: AppTheme.success,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final analyticsAsync = widget.org.isAdmin ? ref.watch(coachingAnalyticsProvider(widget.orgId)) : null;
    final rosterAsync = ref.watch(coachingRosterProvider(_rosterParams));
    final templatesAsync = ref.watch(coachingTemplatesProvider(widget.orgId));
    final myUid = ref.watch(currentUserIdProvider);

    // If Coaching CRM feature requires plan upgrade, show full upgrade gate card instead of broken partial UI.
    if (rosterAsync.hasError) {
      final upgrade = parsePlanUpgradeError(rosterAsync.error!);
      if (upgrade != null) {
        return PlanUpgradeGateCard(
          info: upgrade,
          title: 'CRM 360° de Entrenadores',
          onUpgradeTap: () => widget.onPlanUpgrade(upgrade),
        );
      }
    }

    return RefreshIndicator(
      color: widget.brand.primary,
      backgroundColor: AppTheme.card,
      onRefresh: () async {
        try {
          _refreshCrm();
          await ref
              .read(coachingRosterProvider(_rosterParams).future)
              .then<void>((_) {}, onError: (_) {});
        } catch (_) {}
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 48),
        children: [
          SizedBox(
            width: double.infinity,
            child: ResponsiveContainer.dashboard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                // Coaching Retention Lift Analytics Hero (Admin/Owner only — backend enforces requireAdmin)
                if (analyticsAsync != null)
                  analyticsAsync.when(
                    loading: () => const SizedBox.shrink(),
                    error: (_, __) => const SizedBox.shrink(),
                    data: (a) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppCard(
                          gradient: widget.brand.heroGradient,
                          glow: widget.brand.primary,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('COACHING CRM · IMPACTO EN RETENCIÓN',
                                  style: AppTheme.label.copyWith(color: widget.brand.secondary)),
                              const SizedBox(height: 8),
                              IntrinsicHeight(
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(
                                      child: _HrStatBox(
                                        label: 'CON COACH',
                                        value: '${a.coachedRetentionPct.toStringAsFixed(0)}%',
                                        sub: '${a.coachedMemberCount} clientes',
                                        color: AppTheme.success,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: _HrStatBox(
                                        label: 'MEJORA LIFT',
                                        value: '${a.retentionLiftPct >= 0 ? '+' : ''}${a.retentionLiftPct.toStringAsFixed(0)}%',
                                        sub: 'vs ${a.uncoachedRetentionPct.toStringAsFixed(0)}% sin coach',
                                        color: widget.brand.secondary,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: _HrStatBox(
                                        label: 'ENTRENOS 30D',
                                        value: a.coachedAvgWorkouts30d.toStringAsFixed(1),
                                        sub: 'media guiados',
                                        color: widget.brand.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (a.trainers.isNotEmpty) ...[
                          const SectionHeader('Utilización del Equipo de Entrenadores'),
                          for (final t in a.trainers)
                            AppCard(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(t.coachName,
                                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                                            Text(
                                              '${t.specialty ?? 'Entrenador personal'} · ${t.assignedClients}/${t.capacity} clientes (${t.utilizationPct.toStringAsFixed(0)}%)',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (widget.org.isAdmin || t.coachUserId == myUid)
                                        IconButton(
                                          tooltip: 'Editar capacidad / especialidad',
                                          onPressed: () => _openEditCoachProfile(
                                            coachUserId: t.coachUserId,
                                            coachName: t.coachName,
                                            specialty: t.specialty,
                                            capacity: t.capacity,
                                          ),
                                          icon: const Icon(Icons.edit_outlined, size: 18),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  AnimatedProgressBar(
                                    value: (t.utilizationPct / 100.0).clamp(0.0, 1.0),
                                    height: 7,
                                    color: t.utilizationPct >= 90 ? AppTheme.warning : widget.brand.primary,
                                    trackColor: AppTheme.surface,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    '${t.notesLast30d} notas · ${t.nudgesLast30d} nudges (30d) · ${t.atRiskClients} en riesgo',
                                    style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ],
                    ),
                  )
                else if (rosterAsync.valueOrNull != null)
                  // For non-admin COACHes: show their own utilization & profile editor from staff-accessible roster
                  for (final coach in rosterAsync.valueOrNull!.coaches.where((c) => c.userId == myUid))
                    AppCard(
                      gradient: widget.brand.heroGradient,
                      glow: widget.brand.primary,
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('MI CARGA DE ENTRENADOR',
                                        style: AppTheme.label.copyWith(color: widget.brand.secondary)),
                                    const SizedBox(height: 2),
                                    Text(coach.name,
                                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                                    Text(
                                      '${coach.specialty ?? 'Entrenador personal'} · ${coach.assignedClients}/${coach.capacity} clientes (${coach.utilizationPct.toStringAsFixed(0)}%)',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Editar mi especialidad y capacidad',
                                onPressed: () => _openEditCoachProfile(
                                  coachUserId: coach.userId,
                                  coachName: coach.name,
                                  specialty: coach.specialty,
                                  capacity: coach.capacity,
                                ),
                                icon: const Icon(Icons.edit_outlined, size: 18),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          AnimatedProgressBar(
                            value: (coach.utilizationPct / 100.0).clamp(0.0, 1.0),
                            height: 7,
                            color: coach.utilizationPct >= 90 ? AppTheme.warning : widget.brand.primary,
                            trackColor: AppTheme.surface,
                          ),
                        ],
                      ),
                    ),

                // Club Routine Templates
                SectionHeader(
                  'Plantillas de Rutinas del Club',
                  action: '+ Nueva plantilla',
                  onAction: _openCreateTemplateSheet,
                ),
                templatesAsync.when(
                  loading: () => const SizedBox.shrink(),
                  error: (_, __) => const SizedBox.shrink(),
                  data: (templates) => templates.isEmpty
                      ? const AppCard(
                          child: Text(
                            'Crea plantillas oficiales del club para asignarlas en 1 clic a cualquier cliente.',
                            style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
                          ),
                        )
                      : SizedBox(
                          height: 96,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: templates.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 10),
                            itemBuilder: (_, i) {
                              final t = templates[i];
                              return InkWell(
                                onTap: () => context.push('/routines/${t.id}'),
                                borderRadius: BorderRadius.circular(16),
                                child: Container(
                                  width: 210,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: AppTheme.card,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: widget.brand.primary.withValues(alpha: 0.45)),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        t.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '${t.exercises.length} ejercicios · Plantilla club',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 11, color: widget.brand.secondary),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                ),

                // Client Roster Filter & Search
                const SectionHeader('Cartera de Clientes (CRM)'),
                TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _search = v),
                  decoration: InputDecoration(
                    hintText: 'Buscar cliente por nombre o @usuario...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _search.isNotEmpty
                        ? IconButton(
                            tooltip: 'Limpiar búsqueda',
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _search = '');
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
                    for (final f in const [
                      ('ALL', 'Todos'),
                      ('MY_CLIENTS', 'Mis clientes'),
                      ('UNASSIGNED', 'Sin entrenador'),
                      ('AT_RISK', 'En riesgo'),
                    ])
                      ChoiceChip(
                        label: Text(f.$2),
                        selected: _filter == f.$1,
                        onSelected: (_) => setState(() => _filter = f.$1),
                      ),
                  ],
                ),
                const SizedBox(height: 12),

                rosterAsync.when(
                  loading: () => const ListCardsSkeleton(
                    count: 3,
                    height: 96,
                    padding: EdgeInsets.zero,
                  ),
                  error: (e, _) => ErrorState(apiErrorMessage(e), onRetry: _refreshCrm),
                  data: (roster) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (roster.coaches.length > 1) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                ChoiceChip(
                                  label: const Text('Todos los coaches'),
                                  selected: _coachFilterId == null,
                                  onSelected: (_) => setState(() => _coachFilterId = null),
                                ),
                                for (final coach in roster.coaches)
                                  ChoiceChip(
                                    label: Text(coach.name),
                                    selected: _coachFilterId == coach.userId,
                                    onSelected: (_) => setState(
                                      () => _coachFilterId =
                                          _coachFilterId == coach.userId ? null : coach.userId,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                        if (roster.clients.isEmpty)
                          const AppCard(
                            child: Text(
                              'No hay clientes que coincidan con este filtro.',
                              style: TextStyle(color: AppTheme.textSecondary),
                            ),
                          )
                        else
                          for (final c in roster.clients)
                            _buildClientCrmCard(c, roster.coaches),
                      ],
                    );
                  },
                ),

                // PT Session Packs Ledger & Revenue Forecast
                _buildPtPacksLedgerSection(),
              ],
            ),
          ),
        ),
        ],
      ),
    );
  }

  Widget _buildPtPacksLedgerSection() {
    final packsAsync = ref.watch(
      ptPacksProvider((orgId: widget.orgId, userId: null)),
    );
    final forecastAsync =
        widget.org.isAdmin ? ref.watch(ptRevenueForecastProvider(widget.orgId)) : null;
    final forecast = forecastAsync?.valueOrNull;
    final packs = packsAsync.valueOrNull ?? const <PtSessionPack>[];

    return Column(
      key: const Key('pt_packs_ledger_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Bonos de Sesiones PT (${packs.length})',
          action: '+ Nuevo bono PT',
          onAction: _openCreatePtPackSheet,
        ),
        if (forecast != null) ...[
          AppCard(
            glow: widget.brand.secondary,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'PREVISIÓN DE INGRESOS PT',
                  style: AppTheme.label.copyWith(color: widget.brand.secondary),
                ),
                const SizedBox(height: 8),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _HrStatBox(
                          label: 'DIFERIDO',
                          value: '${forecast.deferredRevenueEur.toStringAsFixed(0)} €',
                          sub: '${forecast.totalRemainingCredits} ses. pend.',
                          color: widget.brand.primary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _HrStatBox(
                          label: 'RECONOCIDO 30D',
                          value: '${forecast.recognizedRevenue30dEur.toStringAsFixed(0)} €',
                          sub: '${forecast.sessionsConsumed30d} impartidas',
                          color: AppTheme.success,
                        ),
                      ),
                    ],
                  ),
                ),
                if (forecast.lowBalanceUpsellCandidates.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    key: const Key('pt_low_balance_upsell_banner'),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.warning.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.warning.withValues(alpha: 0.55)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.trending_up_rounded, size: 16, color: AppTheme.warning),
                            SizedBox(width: 6),
                            Text(
                              'ALERTAS DE RENOVACIÓN (≤ 2 SESIONES)',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.warning,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        for (final u in forecast.lowBalanceUpsellCandidates.take(4))
                          Text(
                            '• ${u.memberName} — ${u.packName} (${u.remainingCredits}/${u.totalCredits} ses.)',
                            style: const TextStyle(fontSize: 12, color: AppTheme.textPrimary),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: OutlinedButton.icon(
              key: const Key('new_pt_pack_btn'),
              onPressed: _busy ? null : _openCreatePtPackSheet,
              icon: Icon(Icons.add_card_rounded, size: 16, color: widget.brand.secondary),
              label: const Text('+ Nuevo bono PT', style: TextStyle(fontSize: 12.5)),
            ),
          ),
        ),
        if (packs.isEmpty)
          const AppCard(
            child: Text(
              'Aún no hay bonos PT activos. Crea el primer bono de 5, 10 o 20 sesiones para controlar créditos e ingresos diferidos.',
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
            ),
          )
        else
          for (final pack in packs.take(12))
            AppCard(
              padding: const EdgeInsets.all(14),
              glow: pack.isLowBalance ? AppTheme.warning : null,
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
                              '${pack.memberName} · ${pack.packName}',
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                            ),
                            Text(
                              '${pack.remainingCredits}/${pack.totalCredits} sesiones restantes'
                              '${widget.org.isAdmin ? ' · ${pack.priceEur.toStringAsFixed(0)} €' : ''}'
                              '${pack.coachName != null ? ' · Coach ${pack.coachName}' : ''}',
                              style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      if (pack.isLowBalance)
                        const _OpsTag(label: 'SALDO BAJO', color: AppTheme.warning)
                      else
                        _OpsTag(
                          label: pack.status,
                          color: pack.isActive ? AppTheme.success : AppTheme.textSecondary,
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  AnimatedProgressBar(
                    value: pack.totalCredits <= 0
                        ? 0.0
                        : (pack.remainingCredits / pack.totalCredits).clamp(0.0, 1.0),
                    height: 6,
                    color: pack.isLowBalance ? AppTheme.warning : widget.brand.primary,
                    trackColor: AppTheme.surface,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (pack.isActive && pack.remainingCredits > 0)
                        ElevatedButton.icon(
                          key: Key('consume_pt_pack_${pack.id}'),
                          onPressed: _busy ? null : () => _consumePtCredit(pack),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: widget.brand.primary,
                            foregroundColor: widget.brand.onPrimary,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          ),
                          icon: const Icon(Icons.remove_circle_outline_rounded, size: 15),
                          label: const Text('-1 Sesión', style: TextStyle(fontSize: 12)),
                        ),
                      if (widget.org.isAdmin)
                        OutlinedButton.icon(
                          key: Key('adjust_pt_pack_${pack.id}'),
                          onPressed: _busy ? null : () => _openAdjustPtPackSheet(pack),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          ),
                          icon: const Icon(Icons.tune_rounded, size: 15),
                          label: const Text('+ Ajustar', style: TextStyle(fontSize: 12)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
      ],
    );
  }

  Widget _buildClientCrmCard(ClientRosterCard c, List<CoachSummary> coaches) {
    final riskColor = SpanishLabels.churnRiskColor(c.churnRiskLevel);
    final myUid = ref.read(currentUserIdProvider);
    final canChangeCoach = coaches.isNotEmpty &&
        (widget.org.isAdmin || c.assignedCoachUserId == null || c.assignedCoachUserId == myUid);
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AvatarWidget(imageUrl: c.profileImageUrl, name: c.name, radius: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                    Text(
                      '${SpanishLabels.membershipStatusLabel(c.membershipStatus)}'
                      '${c.assignedCoachName != null ? ' · Coach: ${c.assignedCoachName}' : ' · Sin entrenador'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: riskColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: riskColor),
                ),
                child: Text(
                  SpanishLabels.churnRiskLabel(c.churnRiskLevel),
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: riskColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Adherencia semanal: ${c.workoutsThisWeek}/${c.targetWorkoutsPerWeek ?? 3} (${c.weeklyAdherencePct}%)',
                  style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                ),
              ),
              if (c.latestReadinessScore != null)
                Text(
                  'Readiness ${c.latestReadinessScore}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: widget.brand.secondary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),
          AnimatedProgressBar(
            value: (c.weeklyAdherencePct / 100.0).clamp(0.0, 1.0),
            height: 6,
            color: c.weeklyAdherencePct >= 75 ? AppTheme.success : AppTheme.warning,
            trackColor: AppTheme.surface,
          ),
          if (c.activeAssignedRoutineName != null) ...[
            const SizedBox(height: 6),
            Text(
              'Plan activo: ${c.activeAssignedRoutineName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: widget.brand.primary, fontWeight: FontWeight.w600),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ElevatedButton.icon(
                onPressed: () => context.push('/club/${widget.orgId}/coaching/client/${c.userId}'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: widget.brand.primary,
                  foregroundColor: widget.brand.onPrimary,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
                icon: const Icon(Icons.person_search_rounded, size: 15),
                label: const Text('Dossier 360°', style: TextStyle(fontSize: 12)),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _openQuickNudge(c),
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6)),
                icon: Icon(Icons.notifications_active_rounded, size: 15, color: widget.brand.secondary),
                label: const Text('Nudge', style: TextStyle(fontSize: 12)),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _openAssignRoutine(c),
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6)),
                icon: const Icon(Icons.assignment_add, size: 15),
                label: const Text('Rutina', style: TextStyle(fontSize: 12)),
              ),
              if (canChangeCoach)
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _openAssignCoachSheet(c, coaches),
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6)),
                  icon: const Icon(Icons.switch_account_rounded, size: 15),
                  label: const Text('Entrenador', style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ STATEFUL MODALS (ZERO LEAKED CONTROLLERS)

class _ExportSheetOutcome {
  final String? snackMessage;
  final String? previewTitle;
  final String? previewContent;
  final PlanUpgradeInfo? upgradeRequired;

  const _ExportSheetOutcome({
    this.snackMessage,
    this.previewTitle,
    this.previewContent,
    this.upgradeRequired,
  });
}

class _ExportReportSheet extends ConsumerStatefulWidget {
  final int orgId;
  final B2bDashboard dash;
  final ReportExportRunner exportRunner;

  const _ExportReportSheet({
    required this.orgId,
    required this.dash,
    required this.exportRunner,
  });

  @override
  ConsumerState<_ExportReportSheet> createState() => _ExportReportSheetState();
}

class _ExportReportSheetState extends ConsumerState<_ExportReportSheet> {
  bool _exporting = false;
  String? _error;

  Future<void> _runExport({
    required String filename,
    required Future<String> Function() fetcher,
    required bool openInBrowser,
    required String previewTitle,
    String Function(String path)? savedMessageBuilder,
  }) async {
    if (_exporting) return;
    setState(() {
      _exporting = true;
      _error = null;
    });
    try {
      final content = await fetcher();
      final res = await widget.exportRunner(
        filename: filename,
        content: content,
        openInBrowser: openInBrowser,
      );
      if (!mounted) return;
      if (res.savedPath != null) {
        final msg = savedMessageBuilder != null
            ? savedMessageBuilder(res.savedPath!)
            : 'Informe guardado en ${res.savedPath}';
        Navigator.of(context).pop(
          _ExportSheetOutcome(snackMessage: msg),
        );
      } else {
        Navigator.of(context).pop(
          _ExportSheetOutcome(previewTitle: previewTitle, previewContent: content),
        );
      }
    } catch (e) {
      if (!mounted) return;
      final upgrade = parsePlanUpgradeError(e);
      if (upgrade != null) {
        Navigator.of(context).pop(_ExportSheetOutcome(upgradeRequired: upgrade));
      } else {
        setState(() {
          _error = apiErrorMessage(e);
          _exporting = false;
        });
      }
    }
  }

  void _copyTextSummary() {
    final d = widget.dash;
    final org = d.organization;
    final summary = StringBuffer()
      ..writeln('Informe Ejecutivo · ${org.name} (${SpanishLabels.orgTypeLabel(org.orgType)})')
      ..writeln('Miembros totales: ${d.totalMembers} (Activos: ${d.activeMembers})')
      ..writeln('Retención: ${d.retentionRatePct.toStringAsFixed(1)}% · Participación 14d: ${d.activeParticipationPct.toStringAsFixed(1)}%')
      ..writeln('Aforo actual: ${d.liveOccupancy}/${org.maxCapacity} (${d.occupancyPercent}%) · Accesos hoy: ${d.checkInsToday}');
    if (!org.isCorporate && org.isAdmin) {
      summary.writeln('MRR estimado: ${d.estimatedMrrEur.toStringAsFixed(2)} € · En riesgo: ${d.mrrAtRiskEur.toStringAsFixed(2)} € (${d.atRiskCount} socios)');
    }
    Clipboard.setData(ClipboardData(text: summary.toString()));
    Navigator.of(context).pop(
      const _ExportSheetOutcome(snackMessage: 'Resumen ejecutivo copiado al portapapeles'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final org = widget.dash.organization;
    final slug = org.slug.isNotEmpty ? org.slug : 'club-${org.id}';
    final repo = ref.read(organizationRepositoryProvider);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Exportar Informe Ejecutivo',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
              org.isAdmin
                  ? 'Descarga datos listos para Excel, Dirección, Póster QR A4 o PDF imprimible.'
                  : 'Descarga el Póster QR A4 del club o copia un resumen operativo para tu equipo.',
              style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 14),
            if (_exporting)
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    AppSpinner(size: 16, strokeWidth: 2),
                    SizedBox(width: 8),
                    Text(
                      'Generando informe...',
                      style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                    ),
                  ],
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.qr_code_2_rounded, color: brand.secondary),
                title: const Text(
                  'Póster QR A4 para pared del club',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text('Cartel imprimible A4 con QR oficial y branding del club'),
                trailing: const Icon(Icons.chevron_right_rounded),
                enabled: !_exporting,
                onTap: () => _runExport(
                  filename: 'poster-qr-$slug.html',
                  fetcher: () => repo.exportQrPosterHtml(widget.orgId),
                  openInBrowser: true,
                  previewTitle: 'Póster QR A4 · ${org.name}',
                  savedMessageBuilder: (path) => 'Póster QR A4 guardado en $path',
                ),
              ),
              if (org.isAdmin) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.table_chart_rounded, color: AppTheme.success),
                  title: const Text('KPIs y Roster (CSV)', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Compatible con Excel y Google Sheets'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  enabled: !_exporting,
                  onTap: () => _runExport(
                    filename: '$slug-kpi.csv',
                    fetcher: () => repo.exportKpiCsv(widget.orgId),
                    openInBrowser: false,
                    previewTitle: 'Vista previa CSV · ${org.name}',
                  ),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.print_rounded, color: brand.primary),
                  title: const Text('Informe Ejecutivo Imprimible (HTML)',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Maquetado corporativo listo para Guardar como PDF'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  enabled: !_exporting,
                  onTap: () => _runExport(
                    filename: '$slug-executive-report.html',
                    fetcher: () => repo.exportExecutiveReportHtml(widget.orgId),
                    openInBrowser: true,
                    previewTitle: 'Informe Ejecutivo HTML · ${org.name}',
                  ),
                ),
                if (org.isCorporate) ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.health_and_safety_rounded, color: brand.secondary),
                    title: const Text('Informe Bienestar RRHH (CSV RGPD)',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('Métricas agregadas con k-anonimato por departamento'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    enabled: !_exporting,
                    onTap: () => _runExport(
                      filename: '$slug-hr-wellbeing.csv',
                      fetcher: () => repo.exportHrReport(widget.orgId, format: 'csv'),
                      openInBrowser: false,
                      previewTitle: 'Informe RRHH CSV · ${org.name}',
                    ),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.data_object_rounded, color: AppTheme.warning),
                    title: const Text('Datos Bienestar RRHH (JSON)',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('Integración con BI / PowerBI / Tableau'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    enabled: !_exporting,
                    onTap: () => _runExport(
                      filename: '$slug-hr-wellbeing.json',
                      fetcher: () => repo.exportHrReport(widget.orgId, format: 'json'),
                      openInBrowser: false,
                      previewTitle: 'Informe RRHH JSON · ${org.name}',
                    ),
                  ),
                ],
              ],
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.copy_all_rounded, color: AppTheme.textSecondary),
                title: const Text('Copiar resumen ejecutivo (Texto)',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Ideal para enviar por WhatsApp, Slack o Email'),
                enabled: !_exporting,
                onTap: _copyTextSummary,
              ),
            ],
          ),
        ),
      );
  }
}

class _OutreachSheet extends ConsumerStatefulWidget {
  final int orgId;
  final OrganizationMemberItem member;
  const _OutreachSheet({required this.orgId, required this.member});

  @override
  ConsumerState<_OutreachSheet> createState() => _OutreachSheetState();
}

class _OutreachSheetState extends ConsumerState<_OutreachSheet> {
  late final TextEditingController _msgCtrl;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _msgCtrl = TextEditingController(
      text: '¡Hola ${widget.member.displayName}! Te echamos de menos por el club. '
          '¿Agendamos esta semana una sesión con nuestro Spotter IA para retomar el ritmo?',
    );
  }

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _msgCtrl.text.trim();
    if (text.length < 3) {
      setState(() => _error = 'Escribe al menos 3 caracteres');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref
          .read(organizationRepositoryProvider)
          .sendOutreach(widget.orgId, widget.member.userId, text);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(e);
        _sending = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Rescatar a ${widget.member.displayName}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              if (widget.member.churnReason.isNotEmpty) ...[
                Text(
                  'Motivo detectado: ${widget.member.churnReason}',
                  style: const TextStyle(fontSize: 12, color: AppTheme.warning),
                ),
                const SizedBox(height: 10),
              ],
              TextField(
                controller: _msgCtrl,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: 'Mensaje directo al chat del socio',
                  errorText: _error,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _sending ? null : () => Navigator.pop(context),
                      child: const Text('Cancelar'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.send_rounded, size: 16),
                      label: Text(_sending ? 'Enviando...' : 'Enviar mensaje'),
                      onPressed: _sending ? null : _send,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}

class _AssignRoutineSheet extends ConsumerStatefulWidget {
  final int orgId;
  final int memberUserId;
  final String memberName;

  const _AssignRoutineSheet({
    required this.orgId,
    required this.memberUserId,
    required this.memberName,
  });

  @override
  ConsumerState<_AssignRoutineSheet> createState() => _AssignRoutineSheetState();
}

class _AssignRoutineSheetState extends ConsumerState<_AssignRoutineSheet> {
  final _noteCtrl = TextEditingController(text: 'Prioriza técnica verificada >85% con el Spotter IA');
  int _targetDays = 4;
  bool _notifyViaChat = true;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _assign(Routine r) async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final assigned = await ref.read(organizationRepositoryProvider).assignRoutine(
            widget.orgId,
            widget.memberUserId,
            r.id,
            coachNote: _noteCtrl.text.trim(),
            targetDaysPerWeek: _targetDays,
            notifyViaChat: _notifyViaChat,
          );
      if (!mounted) return;
      Navigator.of(context).pop(assigned);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(e);
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final templates = ref.watch(coachingTemplatesProvider(widget.orgId)).valueOrNull ?? const <Routine>[];
    final personalAsync = ref.watch(myRoutinesProvider);
    final personal = personalAsync.valueOrNull ?? const <Routine>[];
    final seen = <int>{};
    final routines = <Routine>[
      for (final r in templates)
        if (seen.add(r.id)) r,
      for (final r in personal)
        if (seen.add(r.id)) r,
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Asignar rutina a ${widget.memberName}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              TextField(
                controller: _noteCtrl,
                decoration: const InputDecoration(labelText: 'Nota del entrenador'),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Meta semanal:', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  for (final d in const [2, 3, 4, 5, 6])
                    ChoiceChip(
                      label: Text('${d}d'),
                      selected: _targetDays == d,
                      onSelected: (_) => setState(() => _targetDays = d),
                    ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _notifyViaChat,
                onChanged: (v) => setState(() => _notifyViaChat = v),
                title: const Text('Notificar por chat directo', style: TextStyle(fontSize: 13)),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
                ),
              if (routines.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'Aún no tienes rutinas ni plantillas del club para asignar.',
                    style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 260),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: routines.length,
                    itemBuilder: (_, i) {
                      final r = routines[i];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          r.isClubTemplate ? Icons.workspace_premium_rounded : Icons.list_alt_rounded,
                          color: r.isClubTemplate ? AppTheme.warning : AppTheme.accent,
                        ),
                        title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          '${r.exercises.length} ejercicios${r.isClubTemplate ? ' · Plantilla club' : ''}',
                        ),
                      trailing: ElevatedButton(
                        onPressed: _submitting ? null : () => _assign(r),
                        child: const Text('Asignar'),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MemberManageSheet extends ConsumerStatefulWidget {
  final OrganizationSummary org;
  final OrganizationMemberItem member;
  const _MemberManageSheet({required this.org, required this.member});

  @override
  ConsumerState<_MemberManageSheet> createState() => _MemberManageSheetState();
}

class _MemberManageSheetState extends ConsumerState<_MemberManageSheet> {
  late String _status;
  late String _role;
  late final TextEditingController _planCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _deptCtrl;
  bool _submitting = false;
  String? _priceError;
  String? _submitError;

  @override
  void initState() {
    super.initState();
    _status = widget.member.membershipStatus;
    _role = widget.member.role;
    _planCtrl = TextEditingController(text: widget.member.planName);
    _priceCtrl = TextEditingController(text: widget.member.monthlyPriceEur.toStringAsFixed(2));
    _deptCtrl = TextEditingController(text: widget.member.department ?? '');
  }

  @override
  void dispose() {
    _planCtrl.dispose();
    _priceCtrl.dispose();
    _deptCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final parsed = double.tryParse(_priceCtrl.text.trim().replaceAll(',', '.'));
    if (parsed == null || parsed < 0 || parsed > 5000) {
      setState(() => _priceError = 'Importe entre 0 y 5000');
      return;
    }
    setState(() {
      _priceError = null;
      _submitError = null;
      _submitting = true;
    });
    try {
      await ref.read(organizationRepositoryProvider).updateMember(
            widget.org.id,
            widget.member.userId,
            role: _role,
            membershipStatus: _status,
            planName: _planCtrl.text.trim(),
            monthlyPriceEur: parsed,
            department: widget.org.isCorporate ? _deptCtrl.text.trim() : null,
          );
      if (!mounted) return;
      Navigator.of(context).pop('${widget.member.displayName} actualizado');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitError = apiErrorMessage(e);
        _submitting = false;
      });
    }
  }

  Future<void> _removeMember() async {
    final ok = await showObsidianConfirmDialog(
      context: context,
      title: '¿Dar de baja a ${widget.member.displayName}?',
      message: 'Perderá el acceso QR al club y su plaza quedará liberada.',
      confirmLabel: 'Dar de baja',
      cancelLabel: 'Cancelar',
      icon: Icons.person_remove_rounded,
      destructive: true,
    );
    if (ok != true || !mounted) return;
    setState(() => _submitting = true);
    try {
      await ref.read(organizationRepositoryProvider).removeMember(widget.org.id, widget.member.userId);
      if (!mounted) return;
      Navigator.of(context).pop('${widget.member.displayName} dado de baja');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitError = apiErrorMessage(e);
        _submitting = false;
      });
    }
  }

  Future<void> _transferOwnership() async {
    final ok = await showObsidianConfirmDialog(
      context: context,
      title: '¿Transferir propiedad a ${widget.member.displayName}?',
      message:
          'Pasará a ser el Propietario principal de la organización y tu rol cambiará a Administrador.',
      confirmLabel: 'Transferir propiedad',
      cancelLabel: 'Cancelar',
      icon: Icons.workspace_premium_rounded,
      accentColor: AppTheme.warning,
    );
    if (ok != true || !mounted) return;
    setState(() => _submitting = true);
    try {
      await ref
          .read(organizationRepositoryProvider)
          .transferOwnership(widget.org.id, widget.member.userId);
      if (!mounted) return;
      Navigator.of(context).pop('Propiedad transferida a ${widget.member.displayName}');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitError = apiErrorMessage(e);
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final assignableRoles = widget.org.isOwner ? const ['MEMBER', 'COACH', 'ADMIN'] : const ['MEMBER', 'COACH'];

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Gestionar ${SpanishLabels.memberSingularLabel(widget.org.orgType).toLowerCase()} · ${widget.member.displayName}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
              const SizedBox(height: 12),
              const Text('Estado de cuota / acceso QR',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: const ['ACTIVE', 'TRIAL', 'PENDING', 'PAUSED', 'EXPIRED']
                    .map(
                      (s) => ChoiceChip(
                        label: Text(SpanishLabels.membershipStatusLabel(s)),
                        selected: _status == s,
                        onSelected: (_) => setState(() => _status = s),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 12),
              const Text('Rol en la organización',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: assignableRoles
                    .map(
                      (r) => ChoiceChip(
                        label: Text(SpanishLabels.roleLabel(r, orgType: widget.org.orgType)),
                        selected: _role == r,
                        onSelected: (_) => setState(() => _role = r),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _planCtrl,
                      decoration: const InputDecoration(labelText: 'Tarifa / Plan'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _priceCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(labelText: '€/mes', errorText: _priceError),
                    ),
                  ),
                ],
              ),
              if (widget.org.isCorporate) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _deptCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Departamento',
                    hintText: 'Ej: Ingeniería, Ventas, Diseño',
                  ),
                ),
              ],
              if (_submitError != null) ...[
                const SizedBox(height: 8),
                Text(_submitError!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
              ],
              const SizedBox(height: 16),
              GradientButton(
                label: 'Guardar cambios',
                icon: Icons.save_rounded,
                loading: _submitting,
                onPressed: _submitting ? null : _save,
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _submitting ? null : _removeMember,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.error,
                      side: BorderSide(color: AppTheme.error.withValues(alpha: 0.5)),
                    ),
                    icon: const Icon(Icons.person_remove_rounded, size: 16),
                    label: const Text('Dar de baja'),
                  ),
                  if (widget.org.isOwner && widget.member.membershipStatus == 'ACTIVE')
                    OutlinedButton.icon(
                      onPressed: _submitting ? null : _transferOwnership,
                      icon: const Icon(Icons.workspace_premium_rounded, size: 16, color: AppTheme.warning),
                      label: const Text('Transferir propiedad'),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
  }
}

class _CreateClassSheet extends ConsumerStatefulWidget {
  final int orgId;
  const _CreateClassSheet({required this.orgId});

  @override
  ConsumerState<_CreateClassSheet> createState() => _CreateClassSheetState();
}

class _CreateClassSheetState extends ConsumerState<_CreateClassSheet> {
  final _titleCtrl = TextEditingController();
  final _coachCtrl = TextEditingController(text: 'Coach Club');
  final _roomCtrl = TextEditingController(text: 'Sala Functional');
  final _capCtrl = TextEditingController(text: '18');
  final _durationCtrl = TextEditingController(text: '50');
  final _timeOfDayCtrl = TextEditingController(text: '18:00');

  bool _isRecurring = false;
  String _category = 'STRENGTH';
  DateTime _startTime = DateTime.now().add(const Duration(hours: 3));
  late DateTime _recurringStartDate;
  final Set<int> _selectedWeekdays = {1, 3, 5}; // L, X, V
  int _weeks = 4;

  bool _submitting = false;
  String? _titleError;
  String? _coachError;
  String? _roomError;
  String? _capError;
  String? _durationError;
  String? _weekdaysError;
  String? _timeError;
  String? _submitError;

  static const _categories = ['STRENGTH', 'HIIT', 'MOBILITY', 'SPINNING', 'YOGA', 'WELLNESS'];
  static const _weekdays = [
    (1, 'L'),
    (2, 'M'),
    (3, 'X'),
    (4, 'J'),
    (5, 'V'),
    (6, 'S'),
    (7, 'D'),
  ];
  static const _weekOptions = [2, 4, 6, 8];
  static final RegExp _timeRegex = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _recurringStartDate = _addCalendarDays(DateTime(now.year, now.month, now.day), 1);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _coachCtrl.dispose();
    _roomCtrl.dispose();
    _capCtrl.dispose();
    _durationCtrl.dispose();
    _timeOfDayCtrl.dispose();
    super.dispose();
  }

  ({int hour, int minute})? _parseTimeOfDay(String raw) {
    final trimmed = raw.trim();
    if (!_timeRegex.hasMatch(trimmed)) return null;
    final parts = trimmed.split(':');
    return (hour: int.parse(parts[0]), minute: int.parse(parts[1]));
  }

  List<DateTime> _computePlannedSlots(
    DateTime startDate,
    int weeks,
    Set<int> weekdays,
    int hour,
    int minute,
  ) =>
      computeRecurringClassSlots(
        startDate: startDate,
        weeks: weeks,
        weekdays: weekdays,
        hour: hour,
        minute: minute,
      );

  DateTime _nextMonday() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final delta = (DateTime.monday - today.weekday + 7) % 7;
    return _addCalendarDays(today, delta == 0 ? 7 : delta);
  }

  Future<void> _pickDateTime() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _startTime.isBefore(now) ? now : _startTime,
      firstDate: now,
      lastDate: _addCalendarDays(DateTime(now.year, now.month, now.day), 180),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_startTime),
    );
    if (time == null || !mounted) return;
    setState(() {
      _startTime = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    });
  }

  Future<void> _pickRecurringStartDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = await showDatePicker(
      context: context,
      initialDate: _recurringStartDate.isBefore(today) ? today : _recurringStartDate,
      firstDate: today,
      lastDate: _addCalendarDays(today, 180),
    );
    if (date == null || !mounted) return;
    setState(() {
      _recurringStartDate = DateTime(date.year, date.month, date.day);
      _submitError = null;
    });
  }

  Future<void> _pickRecurringTime() async {
    final parsed = _parseTimeOfDay(_timeOfDayCtrl.text);
    final initial = parsed != null
        ? TimeOfDay(hour: parsed.hour, minute: parsed.minute)
        : const TimeOfDay(hour: 18, minute: 0);
    final time = await showTimePicker(context: context, initialTime: initial);
    if (time == null || !mounted) return;
    final hh = time.hour.toString().padLeft(2, '0');
    final mm = time.minute.toString().padLeft(2, '0');
    setState(() {
      _timeOfDayCtrl.text = '$hh:$mm';
      _timeError = null;
      _submitError = null;
    });
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final title = _titleCtrl.text.trim();
    final coach = _coachCtrl.text.trim();
    final room = _roomCtrl.text.trim();
    final cap = int.tryParse(_capCtrl.text.trim());
    final duration = int.tryParse(_durationCtrl.text.trim());

    final titleErr = title.length < 2
        ? 'Introduce un título de al menos 2 caracteres'
        : (title.length > 120 ? 'Máximo 120 caracteres' : null);
    final coachErr = coach.isEmpty
        ? 'Indica el nombre del entrenador'
        : (coach.length > 80 ? 'Máximo 80 caracteres' : null);
    final roomErr = room.length > 60 ? 'Máximo 60 caracteres' : null;
    final capErr = (cap == null || cap < 1 || cap > 300) ? 'Entre 1 y 300' : null;
    final durErr = (duration == null || duration < 15 || duration > 180) ? 'Entre 15 y 180 min' : null;

    if (!_isRecurring) {
      final isPast = _startTime.isBefore(DateTime.now().subtract(const Duration(minutes: 5)));
      setState(() {
        _titleError = titleErr;
        _coachError = coachErr;
        _roomError = roomErr;
        _capError = capErr;
        _durationError = durErr;
        _weekdaysError = null;
        _timeError = null;
        _submitError = isPast ? 'La hora de inicio debe ser futura' : null;
      });
      if (titleErr != null ||
          coachErr != null ||
          roomErr != null ||
          capErr != null ||
          durErr != null ||
          _submitError != null) {
        return;
      }

      setState(() => _submitting = true);
      try {
        await ref.read(organizationRepositoryProvider).createClass(
              widget.orgId,
              title: title,
              category: _category,
              coachName: coach,
              room: room,
              startTime: _startTime,
              durationMinutes: duration!,
              capacity: cap!,
            );
        if (!mounted) return;
        Navigator.of(context).pop((isRecurring: false, title: title, count: 1));
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _submitError = apiErrorMessage(e);
          _submitting = false;
        });
      }
      return;
    }

    // Recurring schedule validation
    final parsedTime = _parseTimeOfDay(_timeOfDayCtrl.text);
    final daysErr = _selectedWeekdays.isEmpty ? 'Selecciona al menos un día de la semana' : null;
    final timeErr = parsedTime == null ? 'Usa formato HH:mm (ej. 18:30)' : null;
    String? submitErr;

    if (daysErr == null && timeErr == null && parsedTime != null) {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final slots = _computePlannedSlots(
        _recurringStartDate,
        _weeks,
        _selectedWeekdays,
        parsedTime.hour,
        parsedTime.minute,
      );
      if (_recurringStartDate.isBefore(today)) {
        submitErr = 'La fecha de inicio debe ser hoy o futura';
      } else if (slots.isEmpty) {
        submitErr = 'No se generan sesiones con los días elegidos';
      } else if (slots.any((s) => !s.isAfter(now))) {
        submitErr = 'Todas las sesiones recurrentes deben programarse en el futuro';
      } else if (slots.length > 40) {
        submitErr = 'Máximo 40 sesiones por lote (reduce días o semanas)';
      }
    }

    setState(() {
      _titleError = titleErr;
      _coachError = coachErr;
      _roomError = roomErr;
      _capError = capErr;
      _durationError = durErr;
      _weekdaysError = daysErr;
      _timeError = timeErr;
      _submitError = submitErr;
    });
    if (titleErr != null ||
        coachErr != null ||
        roomErr != null ||
        capErr != null ||
        durErr != null ||
        daysErr != null ||
        timeErr != null ||
        submitErr != null) {
      return;
    }

    setState(() => _submitting = true);
    try {
      final sortedDays = _selectedWeekdays.toList()..sort();
      final created = await ref.read(organizationRepositoryProvider).createRecurringClasses(
            widget.orgId,
            title: title,
            category: _category,
            coachName: coach,
            room: room,
            capacity: cap!,
            durationMinutes: duration!,
            startDate: DateFormat('yyyy-MM-dd').format(_recurringStartDate),
            startTimeOfDay: _timeOfDayCtrl.text.trim(),
            daysOfWeek: sortedDays,
            weeks: _weeks,
          );
      if (!mounted) return;
      Navigator.of(context).pop((isRecurring: true, title: title, count: created.length));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitError = apiErrorMessage(e);
        _submitting = false;
      });
    }
  }

  Widget _buildModeToggle(BrandTheme brand) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.border),
        ),
        child: Row(
          children: [
            Expanded(
              flex: 2,
              child: _ModeSegmentButton(
                label: 'Clase única',
                selected: !_isRecurring,
                brand: brand,
                onTap: () => setState(() {
                  _isRecurring = false;
                  _weekdaysError = null;
                  _timeError = null;
                  _submitError = null;
                }),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              flex: 3,
              child: _ModeSegmentButton(
                label: 'Serie recurrente (2–8 sem.)',
                selected: _isRecurring,
                brand: brand,
                onTap: () => setState(() {
                  _isRecurring = true;
                  _submitError = null;
                }),
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final parsedTime = _parseTimeOfDay(_timeOfDayCtrl.text);
    final plannedSlots = (_isRecurring && parsedTime != null)
        ? _computePlannedSlots(
            _recurringStartDate,
            _weeks,
            _selectedWeekdays,
            parsedTime.hour,
            parsedTime.minute,
          )
        : const <DateTime>[];
    final plannedCount = plannedSlots.length;
    final exceedsBatchCap = plannedCount > 40;
    final hasPastSlot = plannedSlots.isNotEmpty && plannedSlots.any((s) => !s.isAfter(DateTime.now()));

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Programar clase dirigida',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              _buildModeToggle(brand),
              const SizedBox(height: 12),
              TextField(
                controller: _titleCtrl,
                onChanged: (_) {
                  if (_titleError != null) setState(() => _titleError = null);
                },
                decoration: InputDecoration(
                  labelText: 'Título',
                  hintText: 'Ej: HIIT Metabólico 45\'',
                  errorText: _titleError,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _categories
                    .map(
                      (c) => ChoiceChip(
                        label: Text(SpanishLabels.classCategoryLabel(c)),
                        selected: _category == c,
                        onSelected: (_) => setState(() => _category = c),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _coachCtrl,
                      onChanged: (_) {
                        if (_coachError != null) setState(() => _coachError = null);
                      },
                      decoration: InputDecoration(labelText: 'Entrenador', errorText: _coachError),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _roomCtrl,
                      onChanged: (_) {
                        if (_roomError != null) setState(() => _roomError = null);
                      },
                      decoration: InputDecoration(labelText: 'Sala', errorText: _roomError),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _capCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) {
                        if (_capError != null) setState(() => _capError = null);
                      },
                      decoration: InputDecoration(labelText: 'Plazas', errorText: _capError),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _durationCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) {
                        if (_durationError != null) setState(() => _durationError = null);
                      },
                      decoration: InputDecoration(labelText: 'Duración (min)', errorText: _durationError),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (!_isRecurring) ...[
                OutlinedButton.icon(
                  onPressed: _pickDateTime,
                  icon: const Icon(Icons.calendar_month_rounded, size: 18),
                  label: Text(
                    'Inicio: ${DateFormat('EEE d MMM · HH:mm', 'es').format(_startTime)} (Cambiar)',
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final p in const [(1, 'En 1h'), (3, 'En 3h'), (24, 'Mañana'), (48, 'En 2 días')])
                      ActionChip(
                        label: Text(p.$2),
                        onPressed: () => setState(
                          () => _startTime = DateTime.now().add(Duration(hours: p.$1)),
                        ),
                      ),
                  ],
                ),
              ] else ...[
                const Text('Días de la semana', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final d in _weekdays)
                      FilterChip(
                        label: Text(d.$2),
                        selected: _selectedWeekdays.contains(d.$1),
                        onSelected: (selected) => setState(() {
                          if (selected) {
                            _selectedWeekdays.add(d.$1);
                          } else {
                            _selectedWeekdays.remove(d.$1);
                          }
                          _weekdaysError = null;
                          _submitError = null;
                        }),
                      ),
                  ],
                ),
                if (_weekdaysError != null) ...[
                  const SizedBox(height: 4),
                  Text(_weekdaysError!, style: const TextStyle(color: AppTheme.error, fontSize: 12)),
                ],
                const SizedBox(height: 10),
                const Text('Duración de la serie', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final w in _weekOptions)
                      ChoiceChip(
                        label: Text('$w sem.'),
                        selected: _weeks == w,
                        onSelected: (_) => setState(() {
                          _weeks = w;
                          _submitError = null;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _pickRecurringStartDate,
                  icon: const Icon(Icons.calendar_today_rounded, size: 17),
                  label: Text('Inicio serie: ${DateFormat('dd/MM/yyyy').format(_recurringStartDate)} (Cambiar)'),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ActionChip(
                      label: const Text('Mañana'),
                      onPressed: () {
                        final now = DateTime.now();
                        setState(() {
                          _recurringStartDate =
                              _addCalendarDays(DateTime(now.year, now.month, now.day), 1);
                          _submitError = null;
                        });
                      },
                    ),
                    ActionChip(
                      label: const Text('Próx. lunes'),
                      onPressed: () => setState(() {
                        _recurringStartDate = _nextMonday();
                        _submitError = null;
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _timeOfDayCtrl,
                  keyboardType: TextInputType.datetime,
                  onChanged: (_) => setState(() {
                    _timeError = null;
                    _submitError = null;
                  }),
                  decoration: InputDecoration(
                    labelText: 'Hora de inicio (HH:mm)',
                    hintText: '18:00',
                    errorText: _timeError,
                    suffixIcon: IconButton(
                      tooltip: 'Elegir hora',
                      icon: const Icon(Icons.schedule_rounded, size: 18),
                      onPressed: _pickRecurringTime,
                    ),
                  ),
                ),
                if (plannedCount > 0) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: (exceedsBatchCap || hasPastSlot ? AppTheme.error : brand.primary)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: (exceedsBatchCap || hasPastSlot ? AppTheme.error : brand.primary)
                            .withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          exceedsBatchCap || hasPastSlot
                              ? Icons.warning_amber_rounded
                              : Icons.repeat_rounded,
                          size: 16,
                          color: exceedsBatchCap || hasPastSlot ? AppTheme.error : brand.secondary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            exceedsBatchCap
                                ? 'Se generarían $plannedCount sesiones (máximo 40 por lote)'
                                : hasPastSlot
                                    ? 'Alguna sesión de hoy ya ha pasado — ajusta la hora o inicia mañana'
                                    : 'Se generarán $plannedCount clases · $_weeks semanas · ${_timeOfDayCtrl.text.trim()}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: exceedsBatchCap || hasPastSlot ? AppTheme.error : brand.secondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
              if (_submitError != null) ...[
                const SizedBox(height: 8),
                Text(_submitError!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
              ],
              const SizedBox(height: 14),
              GradientButton(
                label: _isRecurring ? 'Programar serie recurrente' : 'Publicar clase',
                icon: _isRecurring ? Icons.repeat_rounded : Icons.event_available_rounded,
                loading: _submitting,
                onPressed: _submitting ? null : _submit,
              ),
            ],
          ),
        ),
      );
  }
}

class _ModeSegmentButton extends StatelessWidget {
  final String label;
  final bool selected;
  final BrandTheme brand;
  final VoidCallback onTap;

  const _ModeSegmentButton({
    required this.label,
    required this.selected,
    required this.brand,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? brand.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              alignment: Alignment.center,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? brand.onPrimary : AppTheme.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class _ClassAttendanceRosterSheet extends ConsumerStatefulWidget {
  final int orgId;
  final GymClassItem gymClass;
  final BrandTheme brand;

  const _ClassAttendanceRosterSheet({
    required this.orgId,
    required this.gymClass,
    required this.brand,
  });

  @override
  ConsumerState<_ClassAttendanceRosterSheet> createState() => _ClassAttendanceRosterSheetState();
}

class _ClassAttendanceRosterSheetState extends ConsumerState<_ClassAttendanceRosterSheet> {
  final Map<int, ({String status, int seq})> _userOverrides = {};
  final Set<int> _pendingUsers = {};
  int _mutationSeq = 0;
  int _refreshRequestedAtSeq = 0;
  bool _pendingRefresh = false;
  bool _dirtySinceRefresh = false;
  String? _actionError;

  ClassRosterKey get _rosterKey => (widget.orgId, widget.gymClass.id);

  void _reload() {
    setState(() {
      _userOverrides.removeWhere((uid, _) => !_pendingUsers.contains(uid));
      _pendingRefresh = false;
      _dirtySinceRefresh = false;
      _actionError = null;
    });
    ref.invalidate(classRosterProvider(_rosterKey));
  }

  ClassRoster _applyOverrides(ClassRoster fetched) {
    if (_userOverrides.isEmpty) return fetched;
    final mergedAttendees = fetched.attendees.map((a) {
      final override = _userOverrides[a.userId];
      if (override == null || override.status == a.status) return a;
      return ClassAttendee(
        userId: a.userId,
        displayName: a.displayName,
        username: a.username,
        profileImageUrl: a.profileImageUrl,
        status: override.status,
        membershipStatus: a.membershipStatus,
        bookedAt: a.bookedAt,
        attendanceMarkedAt: DateTime.now(),
      );
    }).toList();

    var confirmed = 0;
    var waitlist = 0;
    var attendedCnt = 0;
    var noShowCnt = 0;
    for (final a in mergedAttendees) {
      switch (a.status) {
        case 'CONFIRMED':
          confirmed++;
        case 'WAITLISTED':
          waitlist++;
        case 'ATTENDED':
          attendedCnt++;
        case 'NO_SHOW':
          noShowCnt++;
      }
    }
    return ClassRoster(
      classInfo: fetched.classInfo,
      confirmedCount: confirmed,
      waitlistCount: waitlist,
      attendedCount: attendedCnt,
      noShowCount: noShowCnt,
      attendees: mergedAttendees,
    );
  }

  Future<void> _markAttendance(ClassAttendee attendee, bool attended) async {
    if (_pendingUsers.contains(attendee.userId)) return;
    if ((attended && attendee.isAttended) || (!attended && attendee.isNoShow)) return;

    final seq = ++_mutationSeq;
    final prevOverride = _userOverrides[attendee.userId];
    final nextStatus = attended ? 'ATTENDED' : 'NO_SHOW';
    setState(() {
      _pendingUsers.add(attendee.userId);
      _actionError = null;
      _userOverrides[attendee.userId] = (status: nextStatus, seq: seq);
    });

    try {
      final updated = await ref.read(organizationRepositoryProvider).markClassAttendance(
            widget.orgId,
            widget.gymClass.id,
            userId: attendee.userId,
            attended: attended,
          );
      if (!mounted) return;
      AppTheme.tap();
      String serverStatus = nextStatus;
      for (final a in updated.attendees) {
        if (a.userId == attendee.userId) {
          serverStatus = a.status;
          break;
        }
      }
      var shouldRefresh = false;
      setState(() {
        _pendingUsers.remove(attendee.userId);
        if (_userOverrides[attendee.userId]?.seq == seq) {
          _userOverrides[attendee.userId] = (status: serverStatus, seq: seq);
        }
        _dirtySinceRefresh = true;
        if (_pendingUsers.isEmpty) {
          _refreshRequestedAtSeq = _mutationSeq;
          _pendingRefresh = true;
          _dirtySinceRefresh = false;
          shouldRefresh = true;
        }
      });
      if (shouldRefresh) {
        ref.invalidate(classRosterProvider(_rosterKey));
        ref.invalidate(organizationDetailProvider(widget.orgId));
      }
    } catch (e) {
      if (!mounted) return;
      var shouldRefresh = false;
      setState(() {
        _pendingUsers.remove(attendee.userId);
        if (_userOverrides[attendee.userId]?.seq == seq) {
          if (prevOverride != null) {
            _userOverrides[attendee.userId] = prevOverride;
          } else {
            _userOverrides.remove(attendee.userId);
          }
        }
        _actionError = apiErrorMessage(e);
        if (_pendingUsers.isEmpty && _dirtySinceRefresh) {
          _refreshRequestedAtSeq = _mutationSeq;
          _pendingRefresh = true;
          _dirtySinceRefresh = false;
          shouldRefresh = true;
        }
      });
      if (shouldRefresh) {
        ref.invalidate(classRosterProvider(_rosterKey));
        ref.invalidate(organizationDetailProvider(widget.orgId));
      }
    }
  }

  String _attendeeStatusLabel(String status) => switch (status.toUpperCase()) {
        'ATTENDED' => 'Presente',
        'NO_SHOW' => 'No-Show',
        'WAITLISTED' => 'Espera',
        'CONFIRMED' => 'Confirmado',
        _ => SpanishLabels.bookingStatusLabel(status),
      };

  Color _attendeeStatusColor(String status) => switch (status.toUpperCase()) {
        'ATTENDED' => AppTheme.success,
        'NO_SHOW' => AppTheme.error,
        'WAITLISTED' => AppTheme.warning,
        'CONFIRMED' => widget.brand.secondary,
        _ => AppTheme.textSecondary,
      };

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<ClassRoster>>(classRosterProvider(_rosterKey), (_, next) {
      if (!mounted || !_pendingRefresh) return;
      if (next is AsyncData<ClassRoster> && !next.isLoading && !next.isRefreshing) {
        setState(() {
          _userOverrides.removeWhere(
            (uid, entry) => !_pendingUsers.contains(uid) && entry.seq <= _refreshRequestedAtSeq,
          );
          _pendingRefresh = false;
        });
      }
    });
    final rosterAsync = ref.watch(classRosterProvider(_rosterKey));
    final cls = widget.gymClass;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.86;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Control de Asistencia',
                          style: AppTheme.label.copyWith(color: widget.brand.secondary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          cls.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '${DateFormat('EEE d MMM · HH:mm', 'es').format(cls.startTime)} · ${cls.coachName}${cls.room != null ? ' · ${cls.room}' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Actualizar lista',
                    visualDensity: VisualDensity.compact,
                    onPressed: _reload,
                    icon: const Icon(Icons.refresh_rounded, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Cerrar asistencia',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Flexible(
                child: rosterAsync.when(
                  loading: () => const ListCardsSkeleton(
                    count: 4,
                    height: 68,
                    padding: EdgeInsets.symmetric(vertical: 8),
                  ),
                  error: (e, _) {
                    final upgrade = parsePlanUpgradeError(e);
                    if (upgrade != null) {
                      return PlanUpgradeGateCard(
                        info: upgrade,
                        title: 'Control de Asistencia',
                      );
                    }
                    return ErrorState(apiErrorMessage(e), onRetry: _reload);
                  },
                  data: (fetched) {
                    final roster = _applyOverrides(fetched);
                    final totalBooked =
                        roster.confirmedCount + roster.attendedCount + roster.noShowCount;
                    final showUpFraction =
                        totalBooked > 0 ? (roster.attendedCount / totalBooked).clamp(0.0, 1.0) : 0.0;
                    final showUpPct = showUpFraction * 100.0;

                    return SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Live Show-Up Rate Banner
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(18),
                              gradient: widget.brand.heroGradient,
                              border: Border.all(
                                color: widget.brand.primary.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Expanded(
                                      child: Text(
                                        'TASA DE ASISTENCIA EN VIVO',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTheme.label,
                                      ),
                                    ),
                                    AnimatedCounter(
                                      value: showUpPct,
                                      suffix: '%',
                                      duration: const Duration(milliseconds: 350),
                                      style: AppTheme.display(26, color: AppTheme.success),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                AnimatedProgressBar(
                                  value: showUpFraction,
                                  height: 7,
                                  color: AppTheme.success,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  totalBooked > 0
                                      ? '${roster.attendedCount} de $totalBooked plazas confirmadas han asistido'
                                      : 'Aún no hay reservas confirmadas para esta sesión',
                                  style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),

                          // 4 KPI Counters (2x2 grid — zero overflow on 360x640 @ 1.25x)
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: _RosterStatBox(
                                    label: 'Confirmados',
                                    value: roster.confirmedCount,
                                    color: widget.brand.secondary,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _RosterStatBox(
                                    label: 'Asistieron',
                                    value: roster.attendedCount,
                                    color: AppTheme.success,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: _RosterStatBox(
                                    label: 'Ausentes (No-Show)',
                                    value: roster.noShowCount,
                                    color: AppTheme.error,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _RosterStatBox(
                                    label: 'Lista de espera',
                                    value: roster.waitlistCount,
                                    color: AppTheme.warning,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          if (_actionError != null) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppTheme.error.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: AppTheme.error),
                              ),
                              child: Text(
                                _actionError!,
                                style: const TextStyle(color: AppTheme.error, fontSize: 12),
                              ),
                            ),
                          ],

                          const SizedBox(height: 12),
                          if (roster.attendees.isEmpty)
                            const EmptyState(
                              icon: Icons.event_seat_rounded,
                              title: 'Sin inscritos todavía',
                              message:
                                  'Cuando los socios reserven plaza aparecerán aquí para pasar lista en 1 toque.',
                            )
                          else
                            for (final a in roster.attendees)
                              _buildAttendeeRow(a),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAttendeeRow(ClassAttendee a) {
    final statusColor = _attendeeStatusColor(a.status);
    final statusLabel = _attendeeStatusLabel(a.status);
    final busy = _pendingUsers.contains(a.userId);

    return AppCard(
      padding: const EdgeInsets.all(12),
      glow: a.isAttended ? AppTheme.success : (a.isNoShow ? AppTheme.error : null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AvatarWidget(imageUrl: a.profileImageUrl, name: a.name, radius: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                    ),
                    Text(
                      '@${a.username}'
                      '${a.membershipStatus != null && a.membershipStatus != 'ACTIVE' ? ' · ${SpanishLabels.membershipStatusLabel(a.membershipStatus)}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: statusColor),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: statusColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (a.isWaitlisted)
            const Text(
              'En lista de espera · Se habilitará asistencia si queda plaza libre',
              style: TextStyle(fontSize: 11, color: AppTheme.warning),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  avatar: Icon(
                    Icons.check_circle_rounded,
                    size: 16,
                    color: a.isAttended ? pickOnColor(AppTheme.success) : AppTheme.success,
                  ),
                  label: Text(
                    'Asistió',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: a.isAttended ? pickOnColor(AppTheme.success) : AppTheme.textPrimary,
                    ),
                  ),
                  selectedColor: AppTheme.success,
                  selected: a.isAttended,
                  onSelected: busy ? null : (_) => _markAttendance(a, true),
                ),
                ChoiceChip(
                  avatar: Icon(
                    Icons.cancel_rounded,
                    size: 16,
                    color: a.isNoShow ? pickOnColor(AppTheme.error) : AppTheme.error,
                  ),
                  label: Text(
                    'Ausente',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: a.isNoShow ? pickOnColor(AppTheme.error) : AppTheme.textPrimary,
                    ),
                  ),
                  selectedColor: AppTheme.error,
                  selected: a.isNoShow,
                  onSelected: busy ? null : (_) => _markAttendance(a, false),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _RosterStatBox extends StatelessWidget {
  final String label;
  final int value;
  final Color color;

  const _RosterStatBox({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 2),
            Text('$value', style: AppTheme.display(22, color: color)),
          ],
        ),
      );
}

class _AnnouncementSheet extends ConsumerStatefulWidget {
  final int orgId;
  final ClubAnnouncement? existing;
  const _AnnouncementSheet({required this.orgId, this.existing});

  @override
  ConsumerState<_AnnouncementSheet> createState() => _AnnouncementSheetState();
}

class _AnnouncementSheetState extends ConsumerState<_AnnouncementSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _contentCtrl;
  late final TextEditingController _deptCtrl;
  late String _category;
  late String _audienceScope;
  late String _priority;
  late bool _pinned;
  late int _expiresInDays; // -1 = keep existing, 0 = no expiry, >0 = days from now
  bool _submitting = false;
  String? _titleError;
  String? _contentError;
  String? _deptError;
  String? _submitError;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _titleCtrl = TextEditingController(text: e?.title ?? '');
    _contentCtrl = TextEditingController(text: e?.content ?? '');
    _deptCtrl = TextEditingController(text: e?.targetDepartment ?? '');
    _category = (e?.category ?? 'GENERAL').toUpperCase();
    _audienceScope = (e?.audienceScope ?? 'ALL').toUpperCase();
    _priority = (e?.priority ?? 'NORMAL').toUpperCase();
    _pinned = e?.pinned ?? true;
    _expiresInDays = (e?.expiresAt != null) ? -1 : 0;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _contentCtrl.dispose();
    _deptCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim();
    final content = _contentCtrl.text.trim();
    final rawDept = _deptCtrl.text.trim();
    setState(() {
      _titleError = title.length < 2 ? 'Escribe un titular' : null;
      _contentError = content.length < 2 ? 'Escribe el mensaje del anuncio' : null;
      _deptError = (_audienceScope == 'DEPARTMENT' && rawDept.isEmpty)
          ? 'Indica el departamento destino'
          : null;
      _submitError = null;
    });
    if (_titleError != null || _contentError != null || _deptError != null) return;
    setState(() => _submitting = true);
    try {
      final expiresAt = _expiresInDays > 0
          ? DateTime.now().add(Duration(days: _expiresInDays))
          : null;
      final dept = _audienceScope == 'DEPARTMENT' ? rawDept : null;
      if (widget.existing != null) {
        await ref.read(organizationRepositoryProvider).updateAnnouncement(
              widget.orgId,
              widget.existing!.id,
              title: title,
              content: content,
              category: _category,
              pinned: _pinned,
              audienceScope: _audienceScope,
              targetDepartment: dept,
              priority: _priority,
              expiresAt: expiresAt,
              clearExpiresAt: _expiresInDays == 0 && widget.existing!.expiresAt != null,
            );
      } else {
        await ref.read(organizationRepositoryProvider).createAnnouncement(
              widget.orgId,
              title: title,
              content: content,
              category: _category,
              pinned: _pinned,
              audienceScope: _audienceScope,
              targetDepartment: dept,
              priority: _priority,
              expiresAt: expiresAt,
            );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitError = apiErrorMessage(e);
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.existing != null ? 'Editar aviso del club' : 'Publicar aviso del club',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('ann_title_field'),
                controller: _titleCtrl,
                decoration: InputDecoration(labelText: 'Titular', errorText: _titleError),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('ann_content_field'),
                controller: _contentCtrl,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: 'Mensaje para los destinatarios',
                  errorText: _contentError,
                ),
              ),
              const SizedBox(height: 10),
              const Text('Prioridad', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final p in const [
                    ('NORMAL', 'Normal'),
                    ('IMPORTANT', 'Importante'),
                    ('URGENT', 'Urgente'),
                  ])
                    ChoiceChip(
                      key: Key('ann_priority_${p.$1}'),
                      label: Text(p.$2),
                      selected: _priority == p.$1,
                      onSelected: (_) => setState(() => _priority = p.$1),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              const Text('Audiencia', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final s in const [
                    ('ALL', 'Todos'),
                    ('DEPARTMENT', 'Departamento'),
                    ('COACH_CLIENTS', 'Clientes coach'),
                    ('AT_RISK', 'En riesgo'),
                  ])
                    ChoiceChip(
                      key: Key('ann_audience_${s.$1}'),
                      label: Text(s.$2),
                      selected: _audienceScope == s.$1,
                      onSelected: (_) => setState(() => _audienceScope = s.$1),
                    ),
                ],
              ),
              if (_audienceScope == 'DEPARTMENT') ...[
                const SizedBox(height: 8),
                TextField(
                  key: const Key('ann_dept_field'),
                  controller: _deptCtrl,
                  onChanged: (_) {
                    if (_deptError != null) setState(() => _deptError = null);
                  },
                  decoration: InputDecoration(
                    labelText: 'Departamento destino',
                    hintText: 'Ej: Ingeniería, Ventas',
                    errorText: _deptError,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              const Text('Categoría', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final c in const [
                    ('GENERAL', 'General'),
                    ('SCHEDULE', 'Horarios'),
                    ('EVENT', 'Eventos'),
                    ('MAINTENANCE', 'Mantenimiento'),
                    ('PROMO', 'Promociones'),
                  ])
                    ChoiceChip(
                      label: Text(c.$2),
                      selected: _category == c.$1,
                      onSelected: (_) => setState(() => _category = c.$1),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              const Text('Caducidad', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (widget.existing?.expiresAt != null)
                    ChoiceChip(
                      key: const Key('ann_expiry_keep'),
                      label: const Text('Mantener actual'),
                      selected: _expiresInDays == -1,
                      onSelected: (_) => setState(() => _expiresInDays = -1),
                    ),
                  for (final d in const [(0, 'Sin caducidad'), (1, '24h'), (7, '7 días'), (30, '30 días')])
                    ChoiceChip(
                      key: Key('ann_expiry_${d.$1}'),
                      label: Text(d.$2),
                      selected: _expiresInDays == d.$1,
                      onSelected: (_) => setState(() => _expiresInDays = d.$1),
                    ),
                ],
              ),
              Material(
                type: MaterialType.transparency,
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _pinned,
                  title: const Text('Fijar en portada y TV Wallboard'),
                  onChanged: (v) => setState(() => _pinned = v),
                ),
              ),
              if (_submitError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(_submitError!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
                ),
              const SizedBox(height: 10),
              GradientButton(
                key: const Key('ann_submit_btn'),
                label: widget.existing != null ? 'Guardar cambios' : 'Publicar anuncio',
                icon: Icons.campaign_rounded,
                loading: _submitting,
                onPressed: _submitting ? null : _submit,
              ),
            ],
          ),
        ),
      );
}

class _CreateSiteSheet extends ConsumerStatefulWidget {
  final OrganizationSummary parentOrg;
  final ValueChanged<PlanUpgradeInfo> onPlanUpgradeRequired;
  const _CreateSiteSheet({required this.parentOrg, required this.onPlanUpgradeRequired});

  @override
  ConsumerState<_CreateSiteSheet> createState() => _CreateSiteSheetState();
}

class _CreateSiteSheetState extends ConsumerState<_CreateSiteSheet> {
  final _nameCtrl = TextEditingController();
  final _labelCtrl = TextEditingController();
  final _cityCtrl = TextEditingController(text: 'Madrid');
  final _capCtrl = TextEditingController(text: '80');
  bool _submitting = false;
  String? _nameError;
  String? _labelError;
  String? _capError;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _labelCtrl.dispose();
    _cityCtrl.dispose();
    _capCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    final label = _labelCtrl.text.trim();
    final cap = int.tryParse(_capCtrl.text.trim());
    setState(() {
      _nameError = name.length < 2 ? 'Mínimo 2 caracteres' : null;
      _labelError = label.length < 2 ? 'Mínimo 2 caracteres' : null;
      _capError = (cap == null || cap < 5 || cap > 2000) ? 'Entre 5 y 2000' : null;
      _error = null;
    });
    if (_nameError != null || _labelError != null || _capError != null) return;
    setState(() => _submitting = true);
    try {
      final created = await ref.read(organizationRepositoryProvider).createSite(
            widget.parentOrg.id,
            name: name,
            siteLabel: label,
            city: _cityCtrl.text.trim(),
            maxCapacity: cap!,
          );
      if (!mounted) return;
      Navigator.of(context).pop(created);
    } catch (e) {
      if (!mounted) return;
      final upgrade = parsePlanUpgradeError(e);
      if (upgrade != null) {
        Navigator.of(context).pop();
        widget.onPlanUpgradeRequired(upgrade);
      } else {
        setState(() {
          _error = apiErrorMessage(e);
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Nueva sede · ${widget.parentOrg.name}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                TextField(
                  controller: _nameCtrl,
                  onChanged: (_) {
                    if (_nameError != null) setState(() => _nameError = null);
                  },
                  decoration: InputDecoration(
                    labelText: 'Nombre del centro',
                    hintText: 'Ej: Titan Arena Sur',
                    errorText: _nameError,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _labelCtrl,
                  onChanged: (_) {
                    if (_labelError != null) setState(() => _labelError = null);
                  },
                  decoration: InputDecoration(
                    labelText: 'Etiqueta de sede',
                    hintText: 'Ej: Sede Sur',
                    errorText: _labelError,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(controller: _cityCtrl, decoration: const InputDecoration(labelText: 'Ciudad')),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _capCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) {
                          if (_capError != null) setState(() => _capError = null);
                        },
                        decoration: InputDecoration(labelText: 'Aforo máx.', errorText: _capError),
                      ),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
                ],
                const SizedBox(height: 14),
                GradientButton(
                  label: 'Crear sede',
                  icon: Icons.hub_rounded,
                  loading: _submitting,
                  onPressed: _submitting ? null : _submit,
                ),
              ],
            ),
          ),
        );
}

class _OrgQuoteSheet extends ConsumerStatefulWidget {
  final OrganizationSummary org;
  final bool annual;
  const _OrgQuoteSheet({required this.org, required this.annual});

  @override
  ConsumerState<_OrgQuoteSheet> createState() => _OrgQuoteSheetState();
}

class _OrgQuoteSheetState extends ConsumerState<_OrgQuoteSheet> {
  final _contactCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  late final TextEditingController _seatsCtrl;
  final _locationsCtrl = TextEditingController(text: '2');
  bool _submitting = false;
  String? _contactError;
  String? _emailError;
  String? _seatsError;
  String? _error;

  @override
  void initState() {
    super.initState();
    _seatsCtrl = TextEditingController(text: '${widget.org.memberCount > 50 ? widget.org.memberCount : 300}');
  }

  @override
  void dispose() {
    _contactCtrl.dispose();
    _emailCtrl.dispose();
    _seatsCtrl.dispose();
    _locationsCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final contact = _contactCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final seats = int.tryParse(_seatsCtrl.text.trim());
    final validEmail = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);
    setState(() {
      _contactError = contact.length < 2 ? 'Mínimo 2 caracteres' : null;
      _emailError = !validEmail ? 'Email inválido' : null;
      _seatsError = (seats == null || seats < 10 || seats > 50000) ? 'Entre 10 y 50.000' : null;
      _error = null;
    });
    if (_contactError != null || _emailError != null || _seatsError != null) return;
    setState(() => _submitting = true);
    try {
      final q = await ref.read(organizationRepositoryProvider).createQuote(
            organizationId: widget.org.id,
            orgType: widget.org.orgType,
            requestedTier: 'ENTERPRISE',
            billingCycle: widget.annual ? 'ANNUAL' : 'MONTHLY',
            estimatedSeats: seats!,
            locationsCount: (int.tryParse(_locationsCtrl.text.trim()) ?? 1).clamp(1, 500),
            companyName: widget.org.name,
            contactName: contact,
            contactEmail: email,
          );
      if (!mounted) return;
      Navigator.of(context).pop(q);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(e);
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Presupuesto Enterprise · ${widget.org.name}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                TextField(
                  controller: _contactCtrl,
                  onChanged: (_) {
                    if (_contactError != null) setState(() => _contactError = null);
                  },
                  decoration: InputDecoration(labelText: 'Persona de contacto', errorText: _contactError),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  onChanged: (_) {
                    if (_emailError != null) setState(() => _emailError = null);
                  },
                  decoration: InputDecoration(labelText: 'Email corporativo', errorText: _emailError),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _seatsCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) {
                          if (_seatsError != null) setState(() => _seatsError = null);
                        },
                        decoration: InputDecoration(labelText: 'Plazas estimadas', errorText: _seatsError),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _locationsCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Nº Sedes'),
                      ),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
                ],
                const SizedBox(height: 14),
                GradientButton(
                  label: 'Enviar solicitud',
                  icon: Icons.send_rounded,
                  loading: _submitting,
                  onPressed: _submitting ? null : _submit,
                ),
              ],
            ),
          ),
        );
}

class _CreateOrgChallengeSheet extends ConsumerStatefulWidget {
  final int orgId;
  final ValueChanged<PlanUpgradeInfo>? onPlanUpgradeRequired;
  const _CreateOrgChallengeSheet({required this.orgId, this.onPlanUpgradeRequired});

  @override
  ConsumerState<_CreateOrgChallengeSheet> createState() => _CreateOrgChallengeSheetState();
}

class _CreateOrgChallengeSheetState extends ConsumerState<_CreateOrgChallengeSheet> {
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _targetCtrl = TextEditingController(text: '100000');
  String _metric = 'total_steps';
  String _teamMode = 'DEPARTMENT';
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _targetCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim();
    final desc = _descCtrl.text.trim();
    if (title.length < 3 || desc.length < 3) {
      setState(() => _error = 'Título y descripción requieren al menos 3 caracteres');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref.read(organizationRepositoryProvider).createOrgChallenge(
            widget.orgId,
            title: title,
            description: desc,
            targetMetric: _metric,
            teamMode: _teamMode,
            targetValue: double.tryParse(_targetCtrl.text.trim().replaceAll(',', '.')),
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      final upgrade = parsePlanUpgradeError(e);
      if (upgrade != null && widget.onPlanUpgradeRequired != null) {
        Navigator.of(context).pop(false);
        widget.onPlanUpgradeRequired!(upgrade);
      } else {
        setState(() {
          _error = apiErrorMessage(e);
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Lanzar Reto Corporativo',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                TextField(
                  controller: _titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nombre del reto',
                    hintText: 'Ej: Desafío 100k Pasos de Primavera',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Descripción'),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final m in const [
                      ('total_steps', 'Pasos'),
                      ('wellness_checkins', 'Check-ins bienestar'),
                      ('total_workouts', 'Entrenamientos'),
                      ('club_checkins', 'Visitas club'),
                    ])
                      ChoiceChip(
                        label: Text(m.$2),
                        selected: _metric == m.$1,
                        onSelected: (_) => setState(() => _metric = m.$1),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Por departamentos'),
                      selected: _teamMode == 'DEPARTMENT',
                      onSelected: (_) => setState(() => _teamMode = 'DEPARTMENT'),
                    ),
                    ChoiceChip(
                      label: const Text('Individual'),
                      selected: _teamMode == 'INDIVIDUAL',
                      onSelected: (_) => setState(() => _teamMode = 'INDIVIDUAL'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _targetCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Objetivo numérico'),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
                ],
                const SizedBox(height: 14),
                GradientButton(
                  label: 'Publicar reto',
                  icon: Icons.emoji_events_rounded,
                  loading: _submitting,
                  onPressed: _submitting ? null : _submit,
                ),
              ],
            ),
          ),
        );
}

class _CreateTemplateSheet extends ConsumerStatefulWidget {
  final int orgId;
  final ValueChanged<PlanUpgradeInfo>? onPlanUpgradeRequired;
  const _CreateTemplateSheet({required this.orgId, this.onPlanUpgradeRequired});

  @override
  ConsumerState<_CreateTemplateSheet> createState() => _CreateTemplateSheetState();
}

class _CreateTemplateSheetState extends ConsumerState<_CreateTemplateSheet> {
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  final _setsCtrl = TextEditingController(text: '3');
  final _repsCtrl = TextEditingController(text: '8-12');
  final List<Exercise> _selectedExercises = [];

  String _search = '';
  bool _submitting = false;
  String? _nameError;
  String? _exercisesError;
  String? _submitError;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _searchCtrl.dispose();
    _setsCtrl.dispose();
    _repsCtrl.dispose();
    super.dispose();
  }

  void _toggleExercise(Exercise ex) {
    setState(() {
      final idx = _selectedExercises.indexWhere((e) => e.id == ex.id);
      if (idx >= 0) {
        _selectedExercises.removeAt(idx);
      } else {
        _selectedExercises.add(ex);
      }
      _exercisesError = null;
    });
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    final sets = (int.tryParse(_setsCtrl.text.trim()) ?? 3).clamp(1, 50);
    final reps = _repsCtrl.text.trim().isEmpty ? '8-12' : _repsCtrl.text.trim();
    setState(() {
      _nameError = name.length < 2 ? 'Introduce un nombre para la plantilla' : null;
      _exercisesError = _selectedExercises.isEmpty
          ? 'Selecciona al menos 1 ejercicio del catálogo'
          : null;
      _submitError = null;
    });
    if (_nameError != null || _exercisesError != null) return;

    setState(() => _submitting = true);
    try {
      final created = await ref.read(coachingRepositoryProvider).createTemplate(widget.orgId, {
        'name': name,
        'description': _descCtrl.text.trim(),
        'isPublic': false,
        'exercises': [
          for (final ex in _selectedExercises)
            {
              'exerciseId': ex.id,
              'targetSets': sets,
              'targetReps': reps,
              'restSeconds': 90,
            },
        ],
      });
      if (!mounted) return;
      Navigator.of(context).pop(created);
    } catch (e) {
      if (!mounted) return;
      final upgrade = parsePlanUpgradeError(e);
      if (upgrade != null && widget.onPlanUpgradeRequired != null) {
        Navigator.of(context).pop();
        widget.onPlanUpgradeRequired!(upgrade);
      } else {
        setState(() {
          _submitError = apiErrorMessage(e);
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final exercisesAsync = ref.watch(allExercisesProvider);
    final q = _search.trim().toLowerCase();
    final selectedIds = _selectedExercises.map((e) => e.id).toSet();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Nueva Plantilla de Rutina del Club',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                onChanged: (_) {
                  if (_nameError != null) setState(() => _nameError = null);
                },
                decoration: InputDecoration(
                  labelText: 'Nombre de la plantilla',
                  hintText: 'Ej: Fuerza Fundamentos 4D',
                  errorText: _nameError,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _descCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Descripción / Nivel objetivo'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _setsCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Series/ej.', isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _repsCtrl,
                      decoration: const InputDecoration(labelText: 'Reps objetivo', isDense: true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Ejercicios del catálogo (${_selectedExercises.length} seleccionados)',
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _search = v),
                decoration: const InputDecoration(
                  hintText: 'Buscar ejercicio del catálogo...',
                  prefixIcon: Icon(Icons.search_rounded, size: 18),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              exercisesAsync.when(
                loading: () => const ListCardsSkeleton(
                  count: 3,
                  height: 56,
                  padding: EdgeInsets.symmetric(vertical: 8),
                ),
                error: (e, _) => Text(
                  apiErrorMessage(e),
                  style: const TextStyle(color: AppTheme.error, fontSize: 12),
                ),
                data: (all) {
                  // Club templates require catalog exercises (backend enforces catalogOnly = true)
                  final catalog = all.where((e) => e.isDefault).toList();
                  final pool = catalog.isNotEmpty ? catalog : all;
                  final filtered = pool.where((e) {
                    if (q.isEmpty) return true;
                    return e.name.toLowerCase().contains(q) ||
                        e.muscleGroup.toLowerCase().contains(q);
                  }).take(16).toList();
                  if (filtered.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        'Sin ejercicios coincidentes en el catálogo.',
                        style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                      ),
                    );
                  }
                  return Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final ex in filtered)
                        FilterChip(
                          label: Text(ex.name),
                          selected: selectedIds.contains(ex.id),
                          onSelected: (_) => _toggleExercise(ex),
                        ),
                    ],
                  );
                },
              ),
              if (_exercisesError != null) ...[
                const SizedBox(height: 8),
                Text(_exercisesError!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
              ],
              if (_submitError != null) ...[
                const SizedBox(height: 8),
                Text(_submitError!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
              ],
              const SizedBox(height: 14),
              GradientButton(
                label: 'Crear plantilla del club',
                icon: Icons.workspace_premium_rounded,
                loading: _submitting,
                onPressed: _submitting ? null : _submit,
              ),
            ],
          ),
        ),
      );
  }
}

class _CrmQuickNudgeSheet extends ConsumerStatefulWidget {
  final int orgId;
  final int clientUserId;
  final String clientName;
  const _CrmQuickNudgeSheet({
    required this.orgId,
    required this.clientUserId,
    required this.clientName,
  });

  @override
  ConsumerState<_CrmQuickNudgeSheet> createState() => _CrmQuickNudgeSheetState();
}

class _CrmQuickNudgeSheetState extends ConsumerState<_CrmQuickNudgeSheet> {
  late final TextEditingController _msgCtrl;
  String _type = 'CHECKIN';
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _msgCtrl = TextEditingController(
      text: '¡Gran trabajo ${widget.clientName}! ¿Cómo llevas las sensaciones de esta semana?',
    );
  }

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final msg = _msgCtrl.text.trim();
    if (msg.length < 3) {
      setState(() => _error = 'Escribe al menos 3 caracteres');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref.read(coachingRepositoryProvider).sendNudge(
            widget.orgId,
            widget.clientUserId,
            nudgeType: _type,
            message: msg,
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(e);
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Enviar Nudge a ${widget.clientName}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: const ['CHECKIN', 'PRAISE', 'RETENTION', 'TECHNIQUE', 'GOAL_REVIEW']
                    .map(
                      (t) => ChoiceChip(
                        label: Text(SpanishLabels.nudgeTypeLabel(t)),
                        selected: _type == t,
                        onSelected: (_) => setState(() => _type = t),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _msgCtrl,
                maxLines: 3,
                decoration: InputDecoration(labelText: 'Mensaje', errorText: _error),
              ),
              const SizedBox(height: 14),
              GradientButton(
                label: 'Enviar ahora',
                icon: Icons.send_rounded,
                loading: _submitting,
                onPressed: _submitting ? null : _submit,
              ),
            ],
          ),
        ),
      );
}

class _EditCoachProfileSheet extends ConsumerStatefulWidget {
  final int orgId;
  final int coachUserId;
  final String coachName;
  final String? initialSpecialty;
  final int initialCapacity;

  const _EditCoachProfileSheet({
    required this.orgId,
    required this.coachUserId,
    required this.coachName,
    this.initialSpecialty,
    required this.initialCapacity,
  });

  @override
  ConsumerState<_EditCoachProfileSheet> createState() => _EditCoachProfileSheetState();
}

class _EditCoachProfileSheetState extends ConsumerState<_EditCoachProfileSheet> {
  late final TextEditingController _specCtrl;
  late final TextEditingController _capCtrl;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _specCtrl = TextEditingController(text: widget.initialSpecialty ?? '');
    _capCtrl = TextEditingController(text: '${widget.initialCapacity}');
  }

  @override
  void dispose() {
    _specCtrl.dispose();
    _capCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final cap = int.tryParse(_capCtrl.text.trim());
    if (cap == null || cap < 1 || cap > 200) {
      setState(() => _error = 'Capacidad debe estar entre 1 y 200');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(coachingRepositoryProvider).updateCoachProfile(
            widget.orgId,
            widget.coachUserId,
            coachSpecialty: _specCtrl.text.trim(),
            coachingCapacity: cap,
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(e);
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Perfil Coach · ${widget.coachName}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _specCtrl,
                decoration: const InputDecoration(
                  labelText: 'Especialidad',
                  hintText: 'Ej: Fuerza, Powerlifting, Recomposición',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _capCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Capacidad máxima de clientes',
                  errorText: _error,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      child: const Text('Cancelar'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _saving ? null : _save,
                      child: const Text('Guardar'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}

// ------------------------------------------------------------------ WAVE 9D ENTERPRISE v4.0 SHEETS

const _kWinBackOfferTypes = <(String, String)>[
  ('DISCOUNT_20', '20% Dto. cuota'),
  ('FREE_PT_SESSION', '1 Sesión PT gratis'),
  ('EXTENSION_7D', '+7 días gratis'),
  ('GUEST_PASS', 'Pase invitado'),
  ('CUSTOM', 'Personalizada'),
];

class _SendWinBackOfferSheet extends ConsumerStatefulWidget {
  final int orgId;
  final OrganizationMemberItem member;
  final ValueChanged<PlanUpgradeInfo> onPlanUpgradeRequired;

  const _SendWinBackOfferSheet({
    required this.orgId,
    required this.member,
    required this.onPlanUpgradeRequired,
  });

  @override
  ConsumerState<_SendWinBackOfferSheet> createState() => _SendWinBackOfferSheetState();
}

class _SendWinBackOfferSheetState extends ConsumerState<_SendWinBackOfferSheet> {
  late final TextEditingController _msgCtrl;
  final _validDaysCtrl = TextEditingController(text: '14');
  String _offerType = 'DISCOUNT_20';
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _msgCtrl = TextEditingController(
      text: '¡Hola ${widget.member.displayName}! Queremos verte de vuelta esta semana. '
          'Enseña este código WIN en recepción para activar tu ventaja exclusiva.',
    );
  }

  @override
  void dispose() {
    _msgCtrl.dispose();
    _validDaysCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final msg = _msgCtrl.text.trim();
    final days = int.tryParse(_validDaysCtrl.text.trim()) ?? 14;
    if (msg.length < 4 || msg.length > 320) {
      setState(() => _error = 'El mensaje debe tener entre 4 y 320 caracteres.');
      return;
    }
    if (days < 1 || days > 60) {
      setState(() => _error = 'La validez debe estar entre 1 y 60 días.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final res = await ref.read(organizationRepositoryProvider).sendRetentionOffer(
            widget.orgId,
            widget.member.userId,
            offerType: _offerType,
            message: msg,
            validDays: days,
          );
      if (!mounted) return;
      Navigator.of(context).pop(res);
    } catch (e) {
      if (!mounted) return;
      final upgrade = parsePlanUpgradeError(e);
      if (upgrade != null) {
        Navigator.of(context).pop();
        widget.onPlanUpgradeRequired(upgrade);
      } else {
        setState(() {
          _error = apiErrorMessage(e);
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Oferta Win-Back · ${widget.member.displayName}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              const Text(
                'Genera un código único WIN-XXXXX rastreable y canjeable en el Quiosco de Recepción.',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final t in _kWinBackOfferTypes)
                    ChoiceChip(
                      key: Key('winback_type_${t.$1}'),
                      label: Text(t.$2),
                      selected: _offerType == t.$1,
                      onSelected: (_) => setState(() => _offerType = t.$1),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('winback_message_field'),
                controller: _msgCtrl,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Mensaje para el socio'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _validDaysCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Validez (días · 1–60)'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
              ],
              const SizedBox(height: 14),
              GradientButton(
                key: const Key('winback_send_btn'),
                label: 'Enviar oferta WIN-XXXXX',
                icon: Icons.local_offer_rounded,
                loading: _submitting,
                onPressed: _submitting ? null : _submit,
              ),
            ],
          ),
        ),
      );
}

class _BatchOutreachSheet extends ConsumerStatefulWidget {
  final int orgId;
  final List<OrganizationMemberItem> members;
  final ValueChanged<PlanUpgradeInfo> onPlanUpgradeRequired;

  const _BatchOutreachSheet({
    required this.orgId,
    required this.members,
    required this.onPlanUpgradeRequired,
  });

  @override
  ConsumerState<_BatchOutreachSheet> createState() => _BatchOutreachSheetState();
}

class _BatchOutreachSheetState extends ConsumerState<_BatchOutreachSheet> {
  final _msgCtrl = TextEditingController(
    text: '¡Te echamos de menos! Usa tu código WIN esta semana en recepción para retomar tu plan con ventaja.',
  );
  int _minRiskScore = 60;
  String _offerType = 'DISCOUNT_20';
  bool _submitting = false;
  String? _error;

  List<int> _eligibleMemberIds() => widget.members
      .where((m) =>
          m.role == 'MEMBER' &&
          m.membershipStatus != 'PENDING' &&
          m.membershipStatus != 'LEFT' &&
          m.churnRiskScore >= _minRiskScore)
      .map((m) => m.userId)
      .toList();

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final msg = _msgCtrl.text.trim();
    if (msg.length < 4 || msg.length > 320) {
      setState(() => _error = 'El mensaje debe tener entre 4 y 320 caracteres.');
      return;
    }
    final matchingIds = _eligibleMemberIds();
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final res = await ref.read(organizationRepositoryProvider).sendBatchOutreach(
            widget.orgId,
            userIds: matchingIds.isEmpty ? null : matchingIds,
            offerType: _offerType,
            message: msg,
          );
      if (!mounted) return;
      Navigator.of(context).pop(res);
    } catch (e) {
      if (!mounted) return;
      final upgrade = parsePlanUpgradeError(e);
      if (upgrade != null) {
        Navigator.of(context).pop();
        widget.onPlanUpgradeRequired(upgrade);
      } else {
        setState(() {
          _error = apiErrorMessage(e);
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Campaña de Retención en Lote',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              const Text(
                'Envía ofertas WIN-XXXXX a la cohorte en riesgo de abandono (con enfriamiento automático para evitar spam).',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 12),
              Text(
                'Umbral de riesgo mínimo (${_eligibleMemberIds().length} socios elegibles)',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final r in const [(50, 'Riesgo ≥ 50'), (60, 'Alto ≥ 60'), (75, 'Crítico ≥ 75')])
                    ChoiceChip(
                      label: Text(r.$2),
                      selected: _minRiskScore == r.$1,
                      onSelected: (_) => setState(() => _minRiskScore = r.$1),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              const Text('Tipo de oferta', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final t in _kWinBackOfferTypes)
                    ChoiceChip(
                      label: Text(t.$2),
                      selected: _offerType == t.$1,
                      onSelected: (_) => setState(() => _offerType = t.$1),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _msgCtrl,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Mensaje de campaña'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
              ],
              const SizedBox(height: 14),
              GradientButton(
                key: const Key('batch_outreach_submit_btn'),
                label: 'Lanzar campaña en lote',
                icon: Icons.campaign_rounded,
                loading: _submitting,
                onPressed: _submitting ? null : _submit,
              ),
            ],
          ),
        ),
      );
}

class _RetentionPlaybooksSheet extends ConsumerStatefulWidget {
  final int orgId;
  final bool canEdit;
  final ValueChanged<PlanUpgradeInfo> onPlanUpgradeRequired;

  const _RetentionPlaybooksSheet({
    required this.orgId,
    this.canEdit = true,
    required this.onPlanUpgradeRequired,
  });

  @override
  ConsumerState<_RetentionPlaybooksSheet> createState() => _RetentionPlaybooksSheetState();
}

class _RetentionPlaybooksSheetState extends ConsumerState<_RetentionPlaybooksSheet> {
  static const _kDefaultTriggers = <(String, String, int, String, String)>[
    (
      'INACTIVE_7D',
      'Nudge Inactividad 7 días',
      7,
      'CHAT_NUDGE',
      '¡Hola! Llevas 7 días sin pasar por el club. ¿Te reservamos tu próxima sesión?',
    ),
    (
      'INACTIVE_14D',
      'Rescate Oferta 14 días',
      14,
      'WINBACK_OFFER',
      'Te echamos de menos: usa tu código WIN esta semana para retomar tu rutina con ventaja.',
    ),
    (
      'INACTIVE_21D',
      'Alerta Crítica 21 días',
      21,
      'WINBACK_OFFER',
      'Queremos verte de vuelta: tienes una sesión PT de reactivación disponible en recepción.',
    ),
    (
      'EXPIRING_SOON',
      'Renovación próxima a vencer',
      7,
      'WINBACK_OFFER',
      'Tu cuota está próxima a renovarse. Renueva esta semana y mantén tus beneficios.',
    ),
    (
      'TRIAL_ENDING',
      'Conversión fin de prueba',
      3,
      'CHAT_NUDGE',
      'Tu periodo de prueba termina pronto. Pregunta en recepción por tu tarifa de bienvenida.',
    ),
  ];

  final Set<String> _busyTriggers = <String>{};
  String? _error;

  Future<void> _togglePlaybook(RetentionPlaybook pb, bool active) async {
    if (!widget.canEdit || _busyTriggers.contains(pb.triggerType)) return;
    setState(() {
      _busyTriggers.add(pb.triggerType);
      _error = null;
    });
    try {
      await ref.read(organizationRepositoryProvider).upsertRetentionPlaybook(
            widget.orgId,
            pb.triggerType,
            name: pb.name,
            inactivityDays: pb.inactivityDays,
            channel: pb.channel,
            messageTemplate: pb.messageTemplate,
            active: active,
          );
      if (!mounted) return;
      ref.invalidate(retentionPlaybooksProvider(widget.orgId));
    } catch (e) {
      if (!mounted) return;
      final upgrade = parsePlanUpgradeError(e);
      if (upgrade != null) {
        Navigator.of(context).pop();
        widget.onPlanUpgradeRequired(upgrade);
      } else {
        setState(() => _error = apiErrorMessage(e));
      }
    } finally {
      if (mounted) setState(() => _busyTriggers.remove(pb.triggerType));
    }
  }

  Future<void> _openPlaybookEditor(RetentionPlaybook initial) async {
    if (!widget.canEdit) return;
    final saved = await showObsidianSheet<RetentionPlaybook>(
      context: context,
      builder: (_) => _EditRetentionPlaybookSheet(
        orgId: widget.orgId,
        initial: initial,
        onPlanUpgradeRequired: widget.onPlanUpgradeRequired,
      ),
    );
    if (saved != null && mounted) {
      ref.invalidate(retentionPlaybooksProvider(widget.orgId));
      ref.invalidate(retentionSummaryProvider(widget.orgId));
      AppTheme.celebrate();
      showBrandedSnackBar(
        context,
        'Playbook "${saved.name}" guardado',
        backgroundColor: AppTheme.success,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final playbooksAsync = ref.watch(retentionPlaybooksProvider(widget.orgId));
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('PLAYBOOKS DE RETENCIÓN IA', style: AppTheme.label),
                      SizedBox(height: 2),
                      Text(
                        'Automatizaciones anti-abandono',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar playbooks',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            if (!widget.canEdit)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'Vista de solo lectura: la activación y edición de playbooks está reservada a Dirección / Admin.',
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
              ),
            const SizedBox(height: 8),
            playbooksAsync.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: AppSpinner(size: 26),
                ),
              ),
              error: (e, _) => ErrorState(
                apiErrorMessage(e),
                onRetry: () => ref.invalidate(retentionPlaybooksProvider(widget.orgId)),
              ),
              data: (playbooks) {
                final existingTriggers = playbooks.map((p) => p.triggerType.toUpperCase()).toSet();
                final missingDefaults = _kDefaultTriggers
                    .where((t) => !existingTriggers.contains(t.$1))
                    .toList();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (playbooks.isEmpty)
                      const AppCard(
                        child: Text(
                          'Aún no hay playbooks configurados en esta organización.',
                          style: TextStyle(color: AppTheme.textSecondary),
                        ),
                      )
                    else
                      for (final pb in playbooks)
                        AppCard(
                          padding: const EdgeInsets.all(12),
                          glow: pb.active ? AppTheme.success : null,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Material(
                                type: MaterialType.transparency,
                                child: SwitchListTile(
                                  key: Key('playbook_toggle_${pb.triggerType}'),
                                  contentPadding: EdgeInsets.zero,
                                  value: pb.active,
                                  onChanged: (!widget.canEdit || _busyTriggers.contains(pb.triggerType))
                                      ? null
                                      : (v) => _togglePlaybook(pb, v),
                                  title: Text(
                                    pb.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${pb.triggerType} · ${pb.inactivityDays}d · ${pb.channel}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                              Text(
                                pb.messageTemplate,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                              if (widget.canEdit) ...[
                                const SizedBox(height: 6),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    key: Key('playbook_edit_${pb.triggerType}'),
                                    onPressed: _busyTriggers.contains(pb.triggerType)
                                        ? null
                                        : () => _openPlaybookEditor(pb),
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    ),
                                    icon: const Icon(Icons.edit_rounded, size: 14),
                                    label: const Text('Editar regla', style: TextStyle(fontSize: 12)),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                    if (widget.canEdit && missingDefaults.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      const Text(
                        'Configurar nuevos disparadores',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final t in missingDefaults)
                            ActionChip(
                              key: Key('playbook_add_${t.$1}'),
                              avatar: const Icon(Icons.add_rounded, size: 15),
                              label: Text(t.$1),
                              onPressed: () => _openPlaybookEditor(
                                RetentionPlaybook(
                                  id: 0,
                                  organizationId: widget.orgId,
                                  triggerType: t.$1,
                                  name: t.$2,
                                  inactivityDays: t.$3,
                                  channel: t.$4,
                                  messageTemplate: t.$5,
                                  active: true,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _EditRetentionPlaybookSheet extends ConsumerStatefulWidget {
  final int orgId;
  final RetentionPlaybook initial;
  final ValueChanged<PlanUpgradeInfo> onPlanUpgradeRequired;

  const _EditRetentionPlaybookSheet({
    required this.orgId,
    required this.initial,
    required this.onPlanUpgradeRequired,
  });

  @override
  ConsumerState<_EditRetentionPlaybookSheet> createState() => _EditRetentionPlaybookSheetState();
}

class _EditRetentionPlaybookSheetState extends ConsumerState<_EditRetentionPlaybookSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _daysCtrl;
  late final TextEditingController _msgCtrl;
  late String _channel;
  late bool _active;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.initial.name);
    _daysCtrl = TextEditingController(text: '${widget.initial.inactivityDays}');
    _msgCtrl = TextEditingController(text: widget.initial.messageTemplate);
    _channel = widget.initial.channel.toUpperCase() == 'WINBACK_OFFER'
        ? 'WINBACK_OFFER'
        : 'CHAT_NUDGE';
    _active = widget.initial.active;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _daysCtrl.dispose();
    _msgCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final days = int.tryParse(_daysCtrl.text.trim());
    final msg = _msgCtrl.text.trim();
    if (name.length < 2) {
      setState(() => _error = 'Indica un nombre de playbook (mín. 2 caracteres).');
      return;
    }
    if (days == null || days < 1 || days > 90) {
      setState(() => _error = 'Los días de inactividad deben estar entre 1 y 90.');
      return;
    }
    if (msg.length < 4 || msg.length > 360) {
      setState(() => _error = 'La plantilla de mensaje debe tener entre 4 y 360 caracteres.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await ref.read(organizationRepositoryProvider).upsertRetentionPlaybook(
            widget.orgId,
            widget.initial.triggerType,
            name: name,
            inactivityDays: days,
            channel: _channel,
            messageTemplate: msg,
            active: _active,
          );
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } catch (e) {
      if (!mounted) return;
      final upgrade = parsePlanUpgradeError(e);
      if (upgrade != null) {
        Navigator.of(context).pop();
        widget.onPlanUpgradeRequired(upgrade);
      } else {
        setState(() {
          _error = apiErrorMessage(e);
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Editar Playbook · ${widget.initial.triggerType}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('playbook_name_field'),
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Nombre del playbook'),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('playbook_days_field'),
                controller: _daysCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Días umbral (1 - 90)'),
              ),
              const SizedBox(height: 10),
              const Text('Canal de automatización',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final c in const [
                    ('CHAT_NUDGE', 'Nudge Chat'),
                    ('WINBACK_OFFER', 'Oferta WIN-XXXXX'),
                  ])
                    ChoiceChip(
                      key: Key('playbook_channel_${c.$1}'),
                      label: Text(c.$2),
                      selected: _channel == c.$1,
                      onSelected: (_) => setState(() => _channel = c.$1),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('playbook_msg_field'),
                controller: _msgCtrl,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Plantilla del mensaje'),
              ),
              Material(
                type: MaterialType.transparency,
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _active,
                  onChanged: (v) => setState(() => _active = v),
                  title: const Text('Playbook activo', style: TextStyle(fontSize: 13)),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 6),
                Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
              ],
              const SizedBox(height: 12),
              GradientButton(
                key: const Key('playbook_save_btn'),
                label: 'Guardar playbook',
                icon: Icons.auto_mode_rounded,
                loading: _saving,
                onPressed: _saving ? null : _save,
              ),
            ],
          ),
        ),
      );
}

class _WaiverTemplateEditorSheet extends ConsumerStatefulWidget {
  final int orgId;
  final WaiverTemplate? initial;

  const _WaiverTemplateEditorSheet({
    required this.orgId,
    this.initial,
  });

  @override
  ConsumerState<_WaiverTemplateEditorSheet> createState() => _WaiverTemplateEditorSheetState();
}

class _WaiverTemplateEditorSheetState extends ConsumerState<_WaiverTemplateEditorSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _bodyCtrl;
  late bool _requireParq;
  late bool _requireIce;
  late bool _requireForAccess;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final w = widget.initial;
    _titleCtrl = TextEditingController(
      text: w?.title ?? 'Consentimiento Informado, Normas del Club y PAR-Q+',
    );
    _bodyCtrl = TextEditingController(
      text: w?.legalBody ??
          'Declaro voluntariamente que me encuentro en condiciones físicas aptas para la práctica deportiva en las instalaciones del club y acepto las normas de seguridad e higiene vigentes.',
    );
    _requireParq = w?.requireParq ?? true;
    _requireIce = w?.requireEmergencyContact ?? true;
    _requireForAccess = w?.requireWaiverForAccess ?? false;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final title = _titleCtrl.text.trim();
    final body = _bodyCtrl.text.trim();
    if (title.length < 3) {
      setState(() => _error = 'El título debe tener al menos 3 caracteres.');
      return;
    }
    if (body.length < 20) {
      setState(() => _error = 'El texto legal debe tener al menos 20 caracteres.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final updated = await ref.read(organizationRepositoryProvider).updateWaiverTemplate(
            widget.orgId,
            title: title,
            legalBody: body,
            requireParq: _requireParq,
            requireEmergencyContact: _requireIce,
            requireWaiverForAccess: _requireForAccess,
          );
      if (!mounted) return;
      Navigator.of(context).pop(updated);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(e);
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Editor de Plantilla Waiver & PAR-Q+',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              const Text(
                'Al guardar cambios en el texto legal se publica una nueva versión y se solicitará firma actualizada.',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('waiver_tpl_title_field'),
                controller: _titleCtrl,
                decoration: const InputDecoration(labelText: 'Título del documento'),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('waiver_tpl_body_field'),
                controller: _bodyCtrl,
                maxLines: 5,
                decoration: const InputDecoration(labelText: 'Texto legal del Waiver'),
              ),
              Material(
                type: MaterialType.transparency,
                child: Column(
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _requireParq,
                      onChanged: (v) => setState(() => _requireParq = v),
                      title: const Text('Incluir cuestionario de salud PAR-Q+ (7 ítems)',
                          style: TextStyle(fontSize: 13)),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _requireIce,
                      onChanged: (v) => setState(() => _requireIce = v),
                      title: const Text('Exigir contacto de emergencia (ICE)',
                          style: TextStyle(fontSize: 13)),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _requireForAccess,
                      onChanged: (v) => setState(() => _requireForAccess = v),
                      title: const Text('Bloquear check-in sin Waiver firmado',
                          style: TextStyle(fontSize: 13)),
                    ),
                  ],
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 6),
                Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
              ],
              const SizedBox(height: 12),
              GradientButton(
                key: const Key('waiver_tpl_save_btn'),
                label: 'Publicar versión de Waiver',
                icon: Icons.verified_user_rounded,
                loading: _saving,
                onPressed: _saving ? null : _save,
              ),
            ],
          ),
        ),
      );
}

class _CreatePtPackSheet extends ConsumerStatefulWidget {
  final int orgId;
  final List<OrganizationMemberItem> members;

  const _CreatePtPackSheet({
    required this.orgId,
    required this.members,
  });

  @override
  ConsumerState<_CreatePtPackSheet> createState() => _CreatePtPackSheetState();
}

class _CreatePtPackSheetState extends ConsumerState<_CreatePtPackSheet> {
  final _searchCtrl = TextEditingController();
  final _nameCtrl = TextEditingController(text: 'Bono 10 Sesiones PT');
  final _creditsCtrl = TextEditingController(text: '10');
  final _priceCtrl = TextEditingController(text: '450.00');
  final _notesCtrl = TextEditingController();
  String _search = '';
  int? _selectedUserId;
  bool _submitting = false;
  String? _error;

  List<OrganizationMemberItem> get _eligibleMembers => widget.members
      .where((m) =>
          m.role == 'MEMBER' &&
          (m.membershipStatus == 'ACTIVE' || m.membershipStatus == 'TRIAL'))
      .toList();

  @override
  void initState() {
    super.initState();
    final eligible = _eligibleMembers;
    if (eligible.isNotEmpty) {
      _selectedUserId = eligible.first.userId;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _nameCtrl.dispose();
    _creditsCtrl.dispose();
    _priceCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final userId = _selectedUserId;
    final packName = _nameCtrl.text.trim();
    final credits = int.tryParse(_creditsCtrl.text.trim());
    final price = double.tryParse(_priceCtrl.text.trim().replaceAll(',', '.'));

    if (userId == null) {
      setState(() => _error = 'Selecciona un socio.');
      return;
    }
    if (packName.length < 2) {
      setState(() => _error = 'Indica un nombre para el bono.');
      return;
    }
    if (credits == null || credits < 1 || credits > 200) {
      setState(() => _error = 'Sesiones entre 1 y 200.');
      return;
    }
    if (price == null || price < 0 || price > 50000) {
      setState(() => _error = 'Importe entre 0 y 50.000 €.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final created = await ref.read(organizationRepositoryProvider).createPtPack(
            widget.orgId,
            userId: userId,
            packName: packName,
            totalCredits: credits,
            priceEur: price,
            notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
          );
      if (!mounted) return;
      Navigator.of(context).pop(created);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(e);
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Nuevo Bono de Sesiones PT',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              Builder(
                builder: (_) {
                  final eligible = _eligibleMembers;
                  if (eligible.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.only(bottom: 10),
                      child: Text(
                        'No hay socios activos o en prueba elegibles para asignar bonos PT.',
                        style: TextStyle(color: AppTheme.warning, fontSize: 12.5),
                      ),
                    );
                  }
                  final q = _search.trim().toLowerCase();
                  final filtered = q.isEmpty
                      ? eligible
                      : eligible
                          .where((m) =>
                              m.displayName.toLowerCase().contains(q) ||
                              m.username.toLowerCase().contains(q))
                          .toList();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('Socio / Cliente activo',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      if (eligible.length > 6) ...[
                        const SizedBox(height: 6),
                        TextField(
                          key: const Key('pt_pack_member_search_field'),
                          controller: _searchCtrl,
                          onChanged: (v) => setState(() => _search = v),
                          decoration: const InputDecoration(
                            hintText: 'Filtrar socio por nombre o @usuario...',
                            prefixIcon: Icon(Icons.search_rounded, size: 18),
                            isDense: true,
                          ),
                        ),
                      ],
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final m in filtered.take(15))
                            ChoiceChip(
                              key: Key('pt_pack_member_chip_${m.userId}'),
                              label: Text(m.displayName),
                              selected: _selectedUserId == m.userId,
                              onSelected: (_) => setState(() => _selectedUserId = m.userId),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                    ],
                  );
                },
              ),
              TextField(
                key: const Key('pt_pack_name_field'),
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Nombre del bono'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('pt_pack_credits_field'),
                      controller: _creditsCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Nº sesiones'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const Key('pt_pack_price_field'),
                      controller: _priceCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Importe (€)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _notesCtrl,
                decoration: const InputDecoration(labelText: 'Notas (opcional)'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
              ],
              const SizedBox(height: 14),
              GradientButton(
                key: const Key('pt_pack_create_submit_btn'),
                label: 'Crear bono PT',
                icon: Icons.add_card_rounded,
                loading: _submitting,
                onPressed: _submitting ? null : _submit,
              ),
            ],
          ),
        ),
      );
}

class _AdjustPtPackSheet extends ConsumerStatefulWidget {
  final int orgId;
  final PtSessionPack pack;

  const _AdjustPtPackSheet({required this.orgId, required this.pack});

  @override
  ConsumerState<_AdjustPtPackSheet> createState() => _AdjustPtPackSheetState();
}

class _AdjustPtPackSheetState extends ConsumerState<_AdjustPtPackSheet> {
  final _deltaCtrl = TextEditingController(text: '2');
  final _reasonCtrl = TextEditingController(text: 'Bonificación de sesiones');
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _deltaCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final delta = int.tryParse(_deltaCtrl.text.trim());
    final reason = _reasonCtrl.text.trim();
    if (delta == null || delta == 0 || delta < -100 || delta > 100) {
      setState(() => _error = 'Introduce un ajuste no nulo entre -100 y +100.');
      return;
    }
    if (reason.length < 2) {
      setState(() => _error = 'Indica un motivo para el ajuste auditado.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final updated = await ref.read(organizationRepositoryProvider).adjustPtCredits(
            widget.orgId,
            widget.pack.id,
            deltaCredits: delta,
            reason: reason,
          );
      if (!mounted) return;
      Navigator.of(context).pop(updated);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(e);
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Ajustar créditos · ${widget.pack.packName}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                '${widget.pack.memberName} · Saldo actual: ${widget.pack.remainingCredits}/${widget.pack.totalCredits}',
                style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('pt_adjust_delta_field'),
                controller: _deltaCtrl,
                keyboardType: const TextInputType.numberWithOptions(signed: true),
                decoration: const InputDecoration(
                  labelText: 'Ajuste de sesiones (ej. +2 o -1)',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('pt_adjust_reason_field'),
                controller: _reasonCtrl,
                decoration: const InputDecoration(labelText: 'Motivo (auditado)'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
              ],
              const SizedBox(height: 14),
              GradientButton(
                key: const Key('pt_adjust_submit_btn'),
                label: 'Aplicar ajuste',
                icon: Icons.tune_rounded,
                loading: _submitting,
                onPressed: _submitting ? null : _submit,
              ),
            ],
          ),
        ),
      );
}
