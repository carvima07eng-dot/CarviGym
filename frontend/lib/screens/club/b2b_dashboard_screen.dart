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
  String _retentionFilter = 'ALL'; // ALL | AT_RISK | HIGH_CRIT | ACTIVE | EXPIRED
  String _opsSearch = '';
  bool _annualBilling = false;

  @override
  void dispose() {
    _qrInputCtrl.dispose();
    _retentionSearchCtrl.dispose();
    _opsSearchCtrl.dispose();
    super.dispose();
  }

  void _invalidateAllOrgProviders() {
    ref.invalidate(b2bDashboardProvider(widget.orgId));
    ref.invalidate(organizationDetailProvider(widget.orgId));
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
    _invalidateAllOrgProviders();
    await ref.read(b2bDashboardProvider(widget.orgId).future).then<void>((_) {}, onError: (_) {});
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

  Future<void> _openOutreachDialog(OrganizationMemberItem member) async {
    final sent = await showDialog<bool>(
      context: context,
      builder: (_) => _OutreachDialog(orgId: widget.orgId, member: member),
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

  Future<void> _openAssignRoutineSheet(OrganizationMemberItem member) async {
    final assigned = await showModalBottomSheet<Routine>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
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
  ) async {
    final changed = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _MemberManageSheet(org: org, member: member),
    );
    if (changed != null && mounted) {
      _invalidateAllOrgProviders();
      showBrandedSnackBar(context, changed, backgroundColor: AppTheme.success);
    }
  }

  Future<void> _openCreateClassSheet(BrandTheme brand) async {
    final result = await showModalBottomSheet<({bool isRecurring, String title, int count})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => Theme(
        data: AppTheme.buildDarkTheme(brand: brand),
        child: _CreateClassSheet(orgId: widget.orgId),
      ),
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
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => Theme(
        data: AppTheme.buildDarkTheme(brand: brand),
        child: _ClassAttendanceRosterSheet(
          orgId: widget.orgId,
          gymClass: cls,
          brand: brand,
        ),
      ),
    );
  }

  Future<void> _openAnnouncementSheet() async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _AnnouncementSheet(orgId: widget.orgId),
    );
    if (created == true && mounted) {
      ref.invalidate(organizationDetailProvider(widget.orgId));
      ref.invalidate(wallboardProvider(widget.orgId));
      showBrandedSnackBar(
        context,
        'Anuncio publicado en el tablón y TV Wallboard',
        backgroundColor: AppTheme.success,
      );
    }
  }

  Future<void> _confirmCancelClass(GymClassItem cls) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Cancelar "${cls.title}"?'),
        content: const Text('Esta clase desaparecerá del horario visible para los socios.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Volver')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.error,
              foregroundColor: pickOnColor(AppTheme.error),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancelar clase'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(organizationRepositoryProvider).cancelClass(widget.orgId, cls.id);
      ref.invalidate(organizationDetailProvider(widget.orgId));
      ref.invalidate(wallboardProvider(widget.orgId));
      if (!mounted) return;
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
      await _refresh();
      if (!mounted) return;
      AppTheme.celebrate();
      showBrandedSnackBar(
        context,
        'Plan actualizado a CarviGym ${SpanishLabels.subscriptionTierLabel(tier)}',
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
    final outcome = await showModalBottomSheet<_ExportSheetOutcome>(
      context: tabCtx,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => Theme(
        data: AppTheme.buildDarkTheme(brand: brand),
        child: _ExportReportSheet(
          orgId: widget.orgId,
          dash: dash,
          exportRunner: widget.exportRunner ?? ReportExporter.saveAndOpenReport,
        ),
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
      final content = outcome.previewContent!;
      await showDialog<void>(
        context: tabCtx,
        builder: (ctx) => AlertDialog(
          title: Text(outcome.previewTitle ?? 'Vista previa del informe'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: SelectableText(
                content.length > 2600 ? '${content.substring(0, 2600)}\n...' : content,
                style: const TextStyle(fontSize: 11.5, fontFamily: 'monospace'),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cerrar')),
            ElevatedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: content));
                Navigator.pop(ctx);
                if (tabCtx.mounted) {
                  showBrandedSnackBar(
                    tabCtx,
                    'Informe copiado al portapapeles',
                    backgroundColor: AppTheme.success,
                  );
                }
              },
              icon: const Icon(Icons.copy_rounded, size: 16),
              label: const Text('Copiar todo'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _openCreateSiteSheet(BuildContext tabCtx, OrganizationSummary org) async {
    final created = await showModalBottomSheet<OrganizationSummary>(
      context: tabCtx,
      isScrollControlled: true,
      useSafeArea: true,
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

  Future<void> _openOrgQuoteSheet(OrganizationSummary org) async {
    final quote = await showModalBottomSheet<QuoteRequest>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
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
            body: dashAsync.when(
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
                        )
                      : _buildRetentionTab(dash, scopedBrand),
                  _buildOperationsTab(tabCtx, dash, scopedBrand),
                  _buildSubscriptionTab(tabCtx, dash, scopedBrand),
                  _CoachingCrmTab(
                    orgId: widget.orgId,
                    org: dash.organization,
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
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 48),
        children: [
          ResponsiveContainer.dashboard(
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
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: (d.participationPct / 100.0).clamp(0.0, 1.0),
                              minHeight: 7,
                              backgroundColor: AppTheme.surface,
                              valueColor: AlwaysStoppedAnimation(brand.primary),
                            ),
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
        ],
      ),
    );
  }

  Widget _buildOverviewHero(BuildContext tabCtx, B2bDashboard dash, BrandTheme brand) {
    final org = dash.organization;

    // 1. Corporate HR Mode — zero gym MRR copy leak!
    if (org.isCorporate) {
      return Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: brand.heroGradient,
          border: Border.all(color: brand.primary.withValues(alpha: 0.55)),
        ),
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
      return Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: brand.heroGradient,
          border: Border.all(color: brand.primary.withValues(alpha: 0.55)),
        ),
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
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: brand.heroGradient,
        border: Border.all(color: brand.primary.withValues(alpha: 0.55)),
      ),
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
    final maxY = peaks.fold<double>(1, (m, e) => e.checkIns > m ? e.checkIns.toDouble() : m) * 1.25;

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
                              toY: peaks[i].checkIns.toDouble(),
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
    final other = (dash.totalMembers - active - trial - expired).clamp(0, dash.totalMembers);
    final total = active + trial + expired + other;

    final slices = <({String label, int count, Color color})>[
      if (active > 0) (label: SpanishLabels.membershipStatusLabel('ACTIVE'), count: active, color: AppTheme.success),
      if (trial > 0) (label: SpanishLabels.membershipStatusLabel('TRIAL'), count: trial, color: brand.secondary),
      if (expired > 0) (label: SpanishLabels.membershipStatusLabel('EXPIRED'), count: expired, color: AppTheme.error),
      if (other > 0) (label: SpanishLabels.membershipStatusLabel('PAUSED'), count: other, color: AppTheme.warning),
    ];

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
                      width: 120,
                      height: 120,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          PieChart(
                            PieChartData(
                              sectionsSpace: 3,
                              centerSpaceRadius: 34,
                              sections: [
                                for (final s in slices)
                                  PieChartSectionData(
                                    value: s.count.toDouble(),
                                    color: s.color,
                                    radius: 22,
                                    showTitle: false,
                                  ),
                              ],
                            ),
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('$total', style: AppTheme.display(22)),
                              const Text('TOTAL', style: TextStyle(fontSize: 9, color: AppTheme.textSecondary)),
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
            onAction: org.isAdmin ? () => _openCreateSiteSheet(tabCtx, org) : null,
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

  Widget _buildRetentionTab(B2bDashboard dash, BrandTheme brand) {
    final org = dash.organization;
    final myUserId = ref.watch(currentUserIdProvider);
    final q = _retentionSearch.trim().toLowerCase();

    final filtered = dash.members.where((m) {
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
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 48),
        children: [
          ResponsiveContainer.dashboard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppCard(
                  glow: dash.atRiskCount > 0 ? AppTheme.warning : AppTheme.success,
                  child: Row(
                    children: [
                      IconBadge(
                        dash.atRiskCount > 0 ? Icons.radar_rounded : Icons.verified_rounded,
                        gradient: dash.atRiskCount > 0 ? AppTheme.fireGradient : AppTheme.successGradient,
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
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Search & Filters
                TextField(
                  controller: _retentionSearchCtrl,
                  onChanged: (v) => setState(() => _retentionSearch = v),
                  decoration: InputDecoration(
                    hintText: 'Buscar por nombre, @usuario o tarifa...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _retentionSearch.isNotEmpty
                        ? IconButton(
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
                    for (final f in const [
                      ('ALL', 'Todos'),
                      ('AT_RISK', 'En riesgo'),
                      ('HIGH_CRIT', 'Crítico / Alto'),
                      ('ACTIVE', 'Activos'),
                      ('EXPIRED', 'Vencidos'),
                    ])
                      ChoiceChip(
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
                      org,
                      m,
                      brand,
                      isSelf: myUserId == m.userId,
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMemberCard(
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
              OutlinedButton.icon(
                onPressed: () => context.push('/club/${org.id}/coaching/client/${m.userId}'),
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6)),
                icon: Icon(Icons.person_search_rounded, size: 15, color: brand.secondary),
                label: const Text('Dossier 360°', style: TextStyle(fontSize: 12)),
              ),
              if (!isSelf)
                OutlinedButton.icon(
                  onPressed: () => _openOutreachDialog(m),
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6)),
                  icon: const Icon(Icons.chat_rounded, size: 15, color: AppTheme.accent),
                  label: const Text('Rescatar', style: TextStyle(fontSize: 12)),
                ),
              OutlinedButton.icon(
                onPressed: () => _openAssignRoutineSheet(m),
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6)),
                icon: Icon(Icons.assignment_add, size: 15, color: brand.primary),
                label: const Text('Asignar rutina', style: TextStyle(fontSize: 12)),
              ),
              if (canManage)
                OutlinedButton.icon(
                  onPressed: () => _openMemberManageSheet(org, m),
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

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 48),
      children: [
        ResponsiveContainer.dashboard(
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
                      onTap: _openAnnouncementSheet,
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
            ],
          ),
        ),
      ],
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

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 48),
      children: [
        ResponsiveContainer.dashboard(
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
                        label: const Text('Mensual'),
                        selected: !_annualBilling,
                        onSelected: (_) => setState(() => _annualBilling = false),
                      ),
                      ChoiceChip(
                        label: const Text('Anual -17%'),
                        selected: _annualBilling,
                        onSelected: (_) => setState(() => _annualBilling = true),
                      ),
                    ],
                  ),
                ),
                for (final plan in plans)
                  AppCard(
                    glow: org.subscriptionTier == plan.tier ? AppTheme.success : null,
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
                            if (org.subscriptionTier == plan.tier)
                              const Chip(label: Text('Actual'))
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
                  ),

                const SizedBox(height: 4),
                OutlinedButton.icon(
                  onPressed: () => _openOrgQuoteSheet(org),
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
      ],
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
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: pct,
            minHeight: 6,
            backgroundColor: AppTheme.surface,
            valueColor: AlwaysStoppedAnimation(pct >= 0.9 ? AppTheme.error : color),
          ),
        ),
      ],
    );
  }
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
  late final TextEditingController _deptsCtrl;
  late final TextEditingController _capCtrl;
  late final TextEditingController _feeCtrl;
  late String _primaryHex;
  late String _secondaryHex;
  late bool _requireApproval;
  bool _dirty = false;
  bool _saving = false;
  bool _uploadingLogo = false;
  String? _capError;
  String? _feeError;
  String? _error;

  static const _swatches = ['#7C5CFF', '#00D9FF', '#22D39B', '#FF4D8D', '#FF8A00', '#FFC53D'];

  @override
  void initState() {
    super.initState();
    final o = widget.org;
    _taglineCtrl = TextEditingController(text: o.tagline ?? '');
    _descCtrl = TextEditingController(text: o.description ?? '');
    _deptsCtrl = TextEditingController(text: o.defaultDepartments ?? '');
    _capCtrl = TextEditingController(text: '${o.maxCapacity}');
    _feeCtrl = TextEditingController(text: o.monthlyFeeEur.toStringAsFixed(2));
    _primaryHex = o.brandColor;
    _secondaryHex = o.secondaryColor;
    _requireApproval = o.requireJoinApproval;
  }

  @override
  void didUpdateWidget(covariant _WhiteLabelStudioCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final switchedOrg = oldWidget.org.id != widget.org.id;
    final serverChanged = oldWidget.org.tagline != widget.org.tagline ||
        oldWidget.org.description != widget.org.description ||
        oldWidget.org.brandColor != widget.org.brandColor ||
        oldWidget.org.secondaryColor != widget.org.secondaryColor ||
        oldWidget.org.maxCapacity != widget.org.maxCapacity ||
        oldWidget.org.monthlyFeeEur != widget.org.monthlyFeeEur ||
        oldWidget.org.defaultDepartments != widget.org.defaultDepartments ||
        oldWidget.org.requireJoinApproval != widget.org.requireJoinApproval;
    if (switchedOrg || (serverChanged && !_dirty)) {
      final o = widget.org;
      _taglineCtrl.text = o.tagline ?? '';
      _descCtrl.text = o.description ?? '';
      _deptsCtrl.text = o.defaultDepartments ?? '';
      _capCtrl.text = '${o.maxCapacity}';
      _feeCtrl.text = o.monthlyFeeEur.toStringAsFixed(2);
      _primaryHex = o.brandColor;
      _secondaryHex = o.secondaryColor;
      _requireApproval = o.requireJoinApproval;
      _dirty = false;
      _capError = null;
      _feeError = null;
      _error = null;
    }
  }

  @override
  void dispose() {
    _taglineCtrl.dispose();
    _descCtrl.dispose();
    _deptsCtrl.dispose();
    _capCtrl.dispose();
    _feeCtrl.dispose();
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

  Future<void> _saveBrand() async {
    final cap = int.tryParse(_capCtrl.text.trim());
    final fee = double.tryParse(_feeCtrl.text.trim().replaceAll(',', '.'));
    setState(() {
      _capError = (cap == null || cap < 5 || cap > 2000) ? 'Entre 5 y 2000' : null;
      _feeError = (fee == null || fee < 0 || fee > 5000) ? 'Entre 0 y 5000 €' : null;
      _error = null;
    });
    if (_capError != null || _feeError != null) return;
    setState(() => _saving = true);
    try {
      await ref.read(organizationRepositoryProvider).updateSubscription(
            widget.org.id,
            brandColor: _primaryHex,
            secondaryColor: _secondaryHex,
            tagline: _taglineCtrl.text.trim(),
            description: _descCtrl.text.trim(),
            defaultDepartments: widget.org.isCorporate ? _deptsCtrl.text.trim() : null,
            maxCapacity: cap,
            monthlyFeeEur: fee,
            requireJoinApproval: _requireApproval,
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
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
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
          if (widget.org.isCorporate) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _deptsCtrl,
              onChanged: (_) => _dirty = true,
              decoration: const InputDecoration(
                labelText: 'Departamentos por defecto (separados por coma)',
                hintText: 'Ingeniería, Producto, Ventas, RRHH',
              ),
            ),
          ],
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
            ],
          ),
          Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _requireApproval,
              onChanged: (v) => setState(() {
                _requireApproval = v;
                _dirty = true;
              }),
              title: const Text('Aprobar manualmente nuevos miembros', style: TextStyle(fontSize: 13)),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 6),
            Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
          ],
          const SizedBox(height: 10),
          GradientButton(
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

  const _CorporateHrTab({
    required this.orgId,
    required this.dash,
    required this.brand,
    required this.onPlanUpgrade,
    required this.onExport,
  });

  @override
  ConsumerState<_CorporateHrTab> createState() => _CorporateHrTabState();
}

class _CorporateHrTabState extends ConsumerState<_CorporateHrTab> {
  double? _dailyCostOverride;
  double? _baselineDaysOverride;
  bool _savingRoi = false;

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
      ref.invalidate(hrDashboardProvider(widget.orgId));
      if (!mounted) return;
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
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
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

  @override
  Widget build(BuildContext context) {
    final challengesAsync = ref.watch(orgChallengesProvider(widget.orgId));

    // RBAC: Corporate COACHes cannot call admin-only /hr-dashboard; show clean department & challenges view.
    if (!widget.dash.organization.isAdmin) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 48),
        children: [
          ResponsiveContainer.dashboard(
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
        ],
      );
    }

    final hrAsync = ref.watch(hrDashboardProvider(widget.orgId));

    return hrAsync.when(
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
          onRefresh: () async => ref.invalidate(hrDashboardProvider(widget.orgId)),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 48),
            children: [
              ResponsiveContainer.dashboard(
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
                              ClipRRect(
                                borderRadius: BorderRadius.circular(5),
                                child: LinearProgressIndicator(
                                  value: (d.participationPct / 100.0).clamp(0.0, 1.0),
                                  minHeight: 7,
                                  backgroundColor: AppTheme.surface,
                                  valueColor: AlwaysStoppedAnimation(widget.brand.primary),
                                ),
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
            ],
          ),
        );
      },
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
  final BrandTheme brand;
  final ValueChanged<PlanUpgradeInfo> onPlanUpgrade;

  const _CoachingCrmTab({
    required this.orgId,
    required this.org,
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
    ref.invalidate(coachingRosterProvider);
    if (widget.org.isAdmin) {
      ref.invalidate(coachingAnalyticsProvider(widget.orgId));
    }
    ref.invalidate(coachingTemplatesProvider(widget.orgId));
    ref.invalidate(b2bDashboardProvider(widget.orgId));
  }

  Future<void> _openCreateTemplateSheet() async {
    final created = await showModalBottomSheet<Routine>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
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
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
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
    final assigned = await showModalBottomSheet<Routine>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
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

    final selectedCoachId = await showModalBottomSheet<int?>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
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
      _refreshCrm();
      if (!mounted) return;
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
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _EditCoachProfileDialog(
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
      onRefresh: () async => _refreshCrm(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 48),
        children: [
          ResponsiveContainer.dashboard(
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
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(5),
                                    child: LinearProgressIndicator(
                                      value: (t.utilizationPct / 100.0).clamp(0.0, 1.0),
                                      minHeight: 7,
                                      backgroundColor: AppTheme.surface,
                                      valueColor: AlwaysStoppedAnimation(
                                        t.utilizationPct >= 90 ? AppTheme.warning : widget.brand.primary,
                                      ),
                                    ),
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
                          ClipRRect(
                            borderRadius: BorderRadius.circular(5),
                            child: LinearProgressIndicator(
                              value: (coach.utilizationPct / 100.0).clamp(0.0, 1.0),
                              minHeight: 7,
                              backgroundColor: AppTheme.surface,
                              valueColor: AlwaysStoppedAnimation(
                                coach.utilizationPct >= 90 ? AppTheme.warning : widget.brand.primary,
                              ),
                            ),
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
              ],
            ),
          ),
        ],
      ),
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
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: (c.weeklyAdherencePct / 100.0).clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: AppTheme.surface,
              valueColor: AlwaysStoppedAnimation(
                c.weeklyAdherencePct >= 75 ? AppTheme.success : AppTheme.warning,
              ),
            ),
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
    final org = widget.dash.organization;
    final slug = org.slug.isNotEmpty ? org.slug : 'club-${org.id}';
    final repo = ref.read(organizationRepositoryProvider);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: SafeArea(
        top: false,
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
                  child: LinearProgressIndicator(minHeight: 3),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.qr_code_2_rounded, color: AppTheme.accent),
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
                  leading: const Icon(Icons.print_rounded, color: AppTheme.primary),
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
                    leading: const Icon(Icons.health_and_safety_rounded, color: AppTheme.accent),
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
      ),
    );
  }
}

class _OutreachDialog extends ConsumerStatefulWidget {
  final int orgId;
  final OrganizationMemberItem member;
  const _OutreachDialog({required this.orgId, required this.member});

  @override
  ConsumerState<_OutreachDialog> createState() => _OutreachDialogState();
}

class _OutreachDialogState extends ConsumerState<_OutreachDialog> {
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
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Rescatar a ${widget.member.displayName}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _sending ? null : () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.send_rounded, size: 16),
            label: Text(_sending ? 'Enviando...' : 'Enviar mensaje'),
            onPressed: _sending ? null : _send,
          ),
        ],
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
      padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SafeArea(
        top: false,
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
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Dar de baja a ${widget.member.displayName}?'),
        content: const Text('Perderá el acceso QR al club y su plaza quedará liberada.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.error,
              foregroundColor: pickOnColor(AppTheme.error),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Dar de baja'),
          ),
        ],
      ),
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
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Transferir propiedad a ${widget.member.displayName}?'),
        content: const Text(
          'Pasará a ser el Propietario principal de la organización y tu rol cambiará a Administrador.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Transferir propiedad'),
          ),
        ],
      ),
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
      padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SafeArea(
        top: false,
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
      padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SafeArea(
        top: false,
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
  const _AnnouncementSheet({required this.orgId});

  @override
  ConsumerState<_AnnouncementSheet> createState() => _AnnouncementSheetState();
}

class _AnnouncementSheetState extends ConsumerState<_AnnouncementSheet> {
  final _titleCtrl = TextEditingController();
  final _contentCtrl = TextEditingController();
  bool _pinned = true;
  bool _submitting = false;
  String? _titleError;
  String? _contentError;
  String? _submitError;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _contentCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim();
    final content = _contentCtrl.text.trim();
    setState(() {
      _titleError = title.length < 2 ? 'Escribe un titular' : null;
      _contentError = content.length < 2 ? 'Escribe el mensaje del anuncio' : null;
      _submitError = null;
    });
    if (_titleError != null || _contentError != null) return;
    setState(() => _submitting = true);
    try {
      await ref.read(organizationRepositoryProvider).createAnnouncement(
            widget.orgId,
            title: title,
            content: content,
            pinned: _pinned,
          );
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
        padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.of(context).viewInsets.bottom + 20),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Publicar aviso del club',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                TextField(
                  controller: _titleCtrl,
                  decoration: InputDecoration(labelText: 'Titular', errorText: _titleError),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _contentCtrl,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: 'Mensaje para todos los socios',
                    errorText: _contentError,
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _pinned,
                  title: const Text('Fijar en portada y TV Wallboard'),
                  onChanged: (v) => setState(() => _pinned = v),
                ),
                if (_submitError != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(_submitError!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
                  ),
                const SizedBox(height: 10),
                GradientButton(
                  label: 'Publicar anuncio',
                  icon: Icons.campaign_rounded,
                  loading: _submitting,
                  onPressed: _submitting ? null : _submit,
                ),
              ],
            ),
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
        padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.of(context).viewInsets.bottom + 20),
        child: SafeArea(
          top: false,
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
        padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.of(context).viewInsets.bottom + 20),
        child: SafeArea(
          top: false,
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
        padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.of(context).viewInsets.bottom + 20),
        child: SafeArea(
          top: false,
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
      padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SafeArea(
        top: false,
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
        padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.of(context).viewInsets.bottom + 20),
        child: SafeArea(
          top: false,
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
        ),
      );
}

class _EditCoachProfileDialog extends ConsumerStatefulWidget {
  final int orgId;
  final int coachUserId;
  final String coachName;
  final String? initialSpecialty;
  final int initialCapacity;

  const _EditCoachProfileDialog({
    required this.orgId,
    required this.coachUserId,
    required this.coachName,
    this.initialSpecialty,
    required this.initialCapacity,
  });

  @override
  ConsumerState<_EditCoachProfileDialog> createState() => _EditCoachProfileDialogState();
}

class _EditCoachProfileDialogState extends ConsumerState<_EditCoachProfileDialog> {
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
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Perfil Coach · ${widget.coachName}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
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
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
          ElevatedButton(onPressed: _saving ? null : _save, child: const Text('Guardar')),
        ],
      );
}
