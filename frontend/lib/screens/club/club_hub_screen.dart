import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../config/spanish_labels.dart';
import '../../config/theme.dart';
import '../../models/coaching.dart';
import '../../models/gamification.dart';
import '../../models/organization.dart';
import '../../providers/coaching_provider.dart';
import '../../providers/organization_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/gamification_repository.dart';
import '../../repositories/organization_repository.dart';
import '../../services/report_exporter.dart';
import '../../services/websocket_service.dart';
import '../../widgets/club/member_pass_sheet.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/ui/ui.dart';

export '../../config/theme.dart' show parseHexColor;

const _kDefaultPlans = <SubscriptionPlan>[
  SubscriptionPlan(
    tier: 'STARTER',
    name: 'Starter',
    tagline: 'Estudios boutique & entrenadores personales',
    monthlyPriceEur: 79,
    annualPriceEur: 790,
    annualSavingsPct: 17,
    maxMemberSeats: 100,
    maxStaffSeats: 3,
    featureLabels: [
      'Pase QR digital y control de aforo en vivo',
      'Reserva de clases con lista de espera automática',
      'Asignación de rutinas a clientes',
    ],
  ),
  SubscriptionPlan(
    tier: 'PRO',
    name: 'Pro · Más vendido',
    tagline: 'Gimnasios independientes, boxes y estudios en crecimiento',
    monthlyPriceEur: 249,
    annualPriceEur: 2490,
    annualSavingsPct: 17,
    maxMemberSeats: 500,
    maxStaffSeats: 15,
    featureLabels: [
      'Radar IA Anti-Abandono y alertas predictivas de baja',
      'CRM 360° de Entrenadores + Plantillas de rutinas',
      'Marca blanca + Quiosco Recepción + TV Wallboard',
    ],
    recommended: true,
  ),
  SubscriptionPlan(
    tier: 'ENTERPRISE',
    name: 'Enterprise / Corporativo',
    tagline: 'Cadenas multi-sede y Bienestar Corporativo RRHH',
    monthlyPriceEur: 599,
    annualPriceEur: 5990,
    annualSavingsPct: 17,
    maxMemberSeats: 5000,
    maxStaffSeats: 100,
    featureLabels: [
      'Panel RRHH con k-anonimato RGPD y ROI de absentismo',
      'Retos por departamentos y gestión Multi-Sede',
      'Exportación ejecutiva CSV/HTML y soporte dedicado',
    ],
  ),
];

typedef ClubExportRunner = Future<ExportSaveResult> Function({
  required String filename,
  required String content,
  required bool openInBrowser,
});

class ClubHubScreen extends ConsumerStatefulWidget {
  @visibleForTesting
  final ClubExportRunner? exportRunner;

  const ClubHubScreen({super.key, this.exportRunner});

  @override
  ConsumerState<ClubHubScreen> createState() => _ClubHubScreenState();
}

class _ClubHubScreenState extends ConsumerState<ClubHubScreen> {
  bool _showShowcase = false;
  bool _busy = false;
  bool _exportingPoster = false;
  bool _annualPricing = true;

  // Dual-mode ROI simulator: false = Gym Retention, true = Corporate HR Wellbeing
  bool _roiCorporateMode = false;

  // Gym ROI sliders
  double _roiMembers = 250;
  double _roiMonthlyFee = 49;
  double _roiMonthlyChurnPct = 6.5;

  // Corporate HR ROI sliders
  double _hrEmployees = 180;
  double _hrDailyCostEur = 185;
  double _hrAbsentDaysPerYear = 9.5;

  // Broadcast Announcements v2 local UX state
  String _annCategoryFilter = 'ALL';
  final Set<int> _dismissedUrgentIds = <int>{};
  final Set<int> _optimisticReadAnnIds = <int>{};

  // Public STOMP subscription (/topic/org/{orgId}/public ONLY — never /staff!)
  int? _subscribedOrgId;
  int? _desiredPublicOrgId;
  bool _publicStompScheduled = false;
  VoidCallback? _unsubOrgPublic;
  StreamSubscription<void>? _reconnectSub;
  Timer? _stompDebounce;

  @override
  void initState() {
    super.initState();
    final ws = ref.read(webSocketServiceProvider);
    _reconnectSub = ws.onReconnect.listen((_) {
      final orgId = _subscribedOrgId;
      if (!mounted || orgId == null) return;
      ref.invalidate(organizationDetailProvider(orgId));
      ref.invalidate(orgAnnouncementsProvider(orgId));
    });
  }

  @override
  void dispose() {
    _stompDebounce?.cancel();
    _reconnectSub?.cancel();
    _reconnectSub = null;
    _unsubOrgPublic?.call();
    _unsubOrgPublic = null;
    super.dispose();
  }

  void _schedulePublicStomp(int? orgId) {
    _desiredPublicOrgId = orgId;
    if (_publicStompScheduled) return;
    _publicStompScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _publicStompScheduled = false;
      if (!mounted) return;
      _syncPublicStomp(_desiredPublicOrgId);
    });
  }

  void _syncPublicStomp(int? orgId) {
    if (orgId == _subscribedOrgId) return;
    _stompDebounce?.cancel();
    _unsubOrgPublic?.call();
    _unsubOrgPublic = null;
    _subscribedOrgId = orgId;
    if (orgId == null) return;
    final ws = ref.read(webSocketServiceProvider);
    _unsubOrgPublic = ws.subscribe('/topic/org/$orgId/public', (_) {
      if (!mounted) return;
      _stompDebounce?.cancel();
      _stompDebounce = Timer(const Duration(milliseconds: 450), () {
        if (!mounted || _subscribedOrgId != orgId) return;
        ref.invalidate(organizationDetailProvider(orgId));
        ref.invalidate(orgAnnouncementsProvider(orgId));
      });
    });
  }

  bool _isCurrentActiveOrg(int orgId) {
    if (_showShowcase) return false;
    final selected = ref.read(selectedOrganizationIdProvider);
    if (selected != null) return selected == orgId;
    final orgs = ref.read(myOrganizationsProvider).valueOrNull;
    if (orgs != null && orgs.isNotEmpty) {
      return orgs.first.id == orgId;
    }
    return true;
  }

  void _selectOrg(int? orgId) {
    if (!mounted) return;
    if (ref.read(selectedOrganizationIdProvider) != orgId && _annCategoryFilter != 'ALL') {
      setState(() => _annCategoryFilter = 'ALL');
    }
    ref.read(selectedOrganizationIdProvider.notifier).state = orgId;
  }

  void _invalidateOrgScope(int orgId) {
    if (!mounted) return;
    ref.invalidate(myOrganizationsProvider);
    ref.invalidate(orgDirectoryProvider);
    ref.invalidate(organizationDetailProvider(orgId));
    ref.invalidate(orgAnnouncementsProvider(orgId));
    ref.invalidate(currentWaiverProvider(orgId));
    ref.invalidate(myPtPacksProvider(orgId));
    ref.invalidate(b2bDashboardProvider(orgId));
    ref.invalidate(wallboardProvider(orgId));
    ref.invalidate(hrDashboardProvider(orgId));
    ref.invalidate(departmentLeaderboardProvider(orgId));
    ref.invalidate(orgChallengesProvider(orgId));
    ref.invalidate(myCoachingPlanProvider(orgId));
  }

  Future<void> _refresh() async {
    try {
      ref.invalidate(myOrganizationsProvider);
      ref.invalidate(orgDirectoryProvider);
      ref.invalidate(clubPlansProvider);
      final selectedId = ref.read(selectedOrganizationIdProvider);
      if (selectedId != null) {
        _invalidateOrgScope(selectedId);
      }
      await ref.read(myOrganizationsProvider.future).then<void>((_) {}, onError: (_) {});
      if (!mounted) return;
      if (selectedId != null) {
        await ref
            .read(organizationDetailProvider(selectedId).future)
            .then<void>((_) {}, onError: (_) {});
      }
    } catch (_) {
      // Never allow RefreshIndicator.onRefresh to throw uncaught errors.
    }
  }

  Future<void> _createDemo(String type) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final org = await ref.read(organizationRepositoryProvider).createDemoSandbox(type: type);
      if (!mounted) return;
      _invalidateOrgScope(org.id);
      _selectOrg(org.id);
      setState(() => _showShowcase = false);
      AppTheme.celebrate();
      final codeSuffix = org.inviteCode.isNotEmpty ? ' · Código: ${org.inviteCode}' : '';
      showBrandedSnackBar(
        context,
        '${org.name} listo para explorar$codeSuffix',
        backgroundColor: AppTheme.success,
      );
    } catch (e) {
      if (!mounted) return;
      showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _joinByCode(String code, {String? department}) async {
    if (code.trim().isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      final org = await ref
          .read(organizationRepositoryProvider)
          .joinByCode(code, department: department);
      if (!mounted) return;
      _invalidateOrgScope(org.id);
      _selectOrg(org.id);
      setState(() => _showShowcase = false);
      AppTheme.celebrate();
      showBrandedSnackBar(
        context,
        '¡Bienvenido a ${org.name}! Tu Pase QR ya está listo.',
        backgroundColor: AppTheme.success,
      );
    } catch (e) {
      if (!mounted) return;
      showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _joinPublicOrg(OrganizationSummary org) async {
    if (_busy) return;
    if (org.myRole != null) {
      _selectOrg(org.id);
      setState(() => _showShowcase = false);
      return;
    }
    if (org.inviteCode.trim().isNotEmpty) {
      await _joinByCode(org.inviteCode.trim());
      return;
    }
    setState(() => _busy = true);
    try {
      final joined = await ref.read(organizationRepositoryProvider).joinPublicOrganization(org.id);
      if (!mounted) return;
      _invalidateOrgScope(joined.id);
      _selectOrg(joined.id);
      setState(() => _showShowcase = false);
      AppTheme.celebrate();
      showBrandedSnackBar(
        context,
        '¡Te has unido a ${joined.name}!',
        backgroundColor: AppTheme.success,
      );
    } catch (e) {
      if (!mounted) return;
      showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openJoinDialog() async {
    final result = await showObsidianSheet<({String code, String? department})>(
      context: context,
      builder: (_) => const _JoinOrganizationSheet(),
    );
    if (result == null || !mounted) return;
    await _joinByCode(result.code, department: result.department);
  }

  Future<void> _openCreateOrgSheet() async {
    final created = await showObsidianSheet<OrganizationSummary>(
      context: context,
      builder: (_) => const _CreateOrganizationSheet(),
    );
    if (created == null || !mounted) return;
    _invalidateOrgScope(created.id);
    _selectOrg(created.id);
    setState(() => _showShowcase = false);
    AppTheme.celebrate();
    final suffix = created.inviteCode.isNotEmpty ? ' · Código: ${created.inviteCode}' : '';
    showBrandedSnackBar(
      context,
      '${created.name} activado$suffix',
      backgroundColor: AppTheme.success,
    );
  }

  Future<void> _openQuoteSheet({String initialTier = 'PRO'}) async {
    final quote = await showObsidianSheet<QuoteRequest>(
      context: context,
      builder: (_) => _QuoteRequestSheet(
        initialTier: initialTier,
        initialOrgType: _roiCorporateMode ? 'CORPORATE' : 'GYM',
        initialBillingCycle: _annualPricing ? 'ANNUAL' : 'MONTHLY',
        initialSeats: (_roiCorporateMode ? _hrEmployees : _roiMembers).round(),
      ),
    );
    if (quote == null || !mounted) return;
    AppTheme.celebrate();
    showBrandedSnackBar(
      context,
      'Presupuesto #${quote.id} enviado · Est. ${quote.estimatedMonthlyEur.toStringAsFixed(0)} €/mes',
      backgroundColor: AppTheme.success,
      duration: const Duration(seconds: 4),
    );
  }

  Future<void> _selfCheckIn(int orgId, {OrganizationSummary? org, BrandTheme? clubBrand}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final res = await ref.read(organizationRepositoryProvider).checkIn(orgId, method: 'QR');
      if (!mounted) return;
      _invalidateOrgScope(orgId);
      if (res.accessGranted) {
        AppTheme.celebrate();
      }
      showBrandedSnackBar(
        context,
        res.message,
        backgroundColor: res.accessGranted
            ? AppTheme.success
            : (res.isWaiverBlocked ? AppTheme.warning : AppTheme.error),
      );
      if (res.isWaiverBlocked && org != null && clubBrand != null && _isCurrentActiveOrg(orgId)) {
        var waiver = ref.read(currentWaiverProvider(orgId)).valueOrNull;
        if (waiver == null) {
          try {
            waiver = await ref.read(organizationRepositoryProvider).getCurrentWaiver(orgId);
          } catch (_) {
            waiver = null;
          }
        }
        if (waiver != null && mounted && _isCurrentActiveOrg(orgId)) {
          await _openWaiverSignSheet(org, waiver, clubBrand);
        }
      }
    } catch (e) {
      if (!mounted) return;
      showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _fetchAndOpenWaiverSignSheet(
    OrganizationSummary org,
    BrandTheme clubBrand,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final waiver = await ref.read(organizationRepositoryProvider).getCurrentWaiver(org.id);
      if (!mounted) return;
      setState(() => _busy = false);
      if (!_isCurrentActiveOrg(org.id)) return;
      await _openWaiverSignSheet(org, waiver, clubBrand);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (!_isCurrentActiveOrg(org.id)) return;
      showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
    }
  }

  Future<void> _openWaiverSignSheet(
    OrganizationSummary org,
    WaiverTemplate waiver,
    BrandTheme clubBrand,
  ) async {
    final signed = await showObsidianSheet<WaiverAcceptance>(
      context: context,
      scopedBrand: clubBrand,
      builder: (_) => _DigitalWaiverSignSheet(org: org, waiver: waiver),
    );
    if (signed == null || !mounted) return;
    _invalidateOrgScope(org.id);
    AppTheme.celebrate();
    showBrandedSnackBar(
      context,
      signed.parqFlagged
          ? 'Waiver v${signed.templateVersion} firmado · Tu club revisará tu PAR-Q+.'
          : 'Waiver v${signed.templateVersion} & PAR-Q+ firmado con éxito.',
      backgroundColor: signed.parqFlagged ? AppTheme.warning : AppTheme.success,
      duration: const Duration(seconds: 4),
    );
  }

  Future<void> _markAnnouncementRead(int orgId, ClubAnnouncement ann, {bool dismissUrgent = false}) async {
    setState(() {
      _optimisticReadAnnIds.add(ann.id);
      if (dismissUrgent) _dismissedUrgentIds.add(ann.id);
    });
    try {
      await ref.read(organizationRepositoryProvider).markAnnouncementRead(orgId, ann.id);
      if (!mounted) return;
      ref.invalidate(orgAnnouncementsProvider(orgId));
      ref.invalidate(organizationDetailProvider(orgId));
    } catch (e) {
      if (!mounted) return;
      setState(() => _optimisticReadAnnIds.remove(ann.id));
      showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
    }
  }

  Future<void> _toggleBooking(int orgId, GymClassItem item) async {
    if (_busy || item.isAttendanceFinalized) return;
    setState(() => _busy = true);
    try {
      final repo = ref.read(organizationRepositoryProvider);
      final updated = item.isBooked
          ? await repo.cancelBooking(orgId, item.id)
          : await repo.bookClass(orgId, item.id);
      if (!mounted) return;
      ref.invalidate(organizationDetailProvider(orgId));
      ref.invalidate(wallboardProvider(orgId));
      AppTheme.impact();
      final msg = switch (updated.myBookingStatus) {
        'CONFIRMED' => 'Plaza confirmada en ${item.title}',
        'WAITLISTED' => 'Añadido a lista de espera en ${item.title}',
        'ATTENDED' => 'Asistencia confirmada en ${item.title}',
        'NO_SHOW' => 'Falta registrada en ${item.title}',
        _ => 'Reserva cancelada',
      };
      showBrandedSnackBar(context, msg);
    } catch (e) {
      if (!mounted) return;
      showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _updateGdprConsent(OrganizationSummary org, bool share) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(organizationRepositoryProvider)
          .updateMyMembership(org.id, shareWellnessAggregate: share);
      if (!mounted) return;
      _invalidateOrgScope(org.id);
      AppTheme.tap();
      showBrandedSnackBar(
        context,
        share
            ? 'Consentimiento RGPD activado: solo se comparten promedios anónimos (k≥5).'
            : 'Consentimiento RGPD desactivado: tus métricas quedan 100% privadas.',
        backgroundColor: share ? AppTheme.success : AppTheme.cardHigh,
      );
    } catch (e) {
      if (!mounted) return;
      showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _updateCoachWellnessConsent(OrganizationSummary org, bool share) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(organizationRepositoryProvider)
          .updateMyMembership(org.id, shareWellnessWithCoach: share);
      if (!mounted) return;
      _invalidateOrgScope(org.id);
      AppTheme.tap();
      showBrandedSnackBar(
        context,
        share
            ? 'Telemetría Wellness compartida con tu entrenador asignado.'
            : 'Telemetría Wellness privada para tu entrenador.',
        backgroundColor: share ? AppTheme.success : AppTheme.cardHigh,
      );
    } catch (e) {
      if (!mounted) return;
      showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editMyDepartment(OrganizationSummary org) async {
    final dept = await showObsidianSheet<String>(
      context: context,
      scopedBrand: brandThemeFromOrganization(org),
      builder: (_) => _DepartmentEditSheet(
        initialDepartment: org.myDepartment ?? '',
        suggestions: (org.defaultDepartments ?? '')
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
      ),
    );
    if (dept == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(organizationRepositoryProvider).updateMyMembership(org.id, department: dept);
      if (!mounted) return;
      _invalidateOrgScope(org.id);
      showBrandedSnackBar(
        context,
        'Departamento actualizado a "$dept"',
        backgroundColor: AppTheme.success,
      );
    } catch (e) {
      if (!mounted) return;
      showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _joinChallenge(int orgId, Challenge c) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(gamificationRepositoryProvider).joinChallenge(c.id);
      if (!mounted) return;
      ref.invalidate(orgChallengesProvider(orgId));
      AppTheme.celebrate();
      showBrandedSnackBar(
        context,
        '¡Inscrito en "${c.title}"!',
        backgroundColor: AppTheme.success,
      );
    } catch (e) {
      if (!mounted) return;
      showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openChallengeDepartmentStandings(int orgId, Challenge c) async {
    await showObsidianSheet<void>(
      context: context,
      builder: (_) => _DepartmentChallengeStandingsSheet(orgId: orgId, challenge: c),
    );
  }

  Future<void> _exportQrPoster(OrganizationSummary org, BrandTheme clubBrand) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _exportingPoster = true;
    });
    try {
      final html = await ref.read(organizationRepositoryProvider).exportQrPosterHtml(org.id);
      if (!mounted) return;
      final slug = org.slug.isNotEmpty ? org.slug : 'club-${org.id}';
      final runner = widget.exportRunner ?? ReportExporter.saveAndOpenReport;
      final res = await runner(
        filename: 'poster-qr-$slug.html',
        content: html,
        openInBrowser: true,
      );
      if (!mounted) return;
      setState(() => _exportingPoster = false);
      if (res.savedPath != null) {
        AppTheme.celebrate();
        showBrandedSnackBar(
          context,
          'Póster QR A4 guardado en ${res.savedPath}',
          backgroundColor: AppTheme.success,
          duration: const Duration(seconds: 4),
        );
      } else {
        await showExportPreviewSheet(
          context,
          title: 'Póster QR A4 · ${org.name}',
          content: html,
          copiedSnackMessage: 'Póster QR copiado al portapapeles',
          scopedBrand: clubBrand,
        );
      }
    } catch (e) {
      if (!mounted) return;
      showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _exportingPoster = false;
        });
      }
    }
  }

  Future<void> _leaveOrganization(OrganizationSummary org) async {
    final isSoloOwner = org.myRole == 'OWNER' && org.memberCount <= 1;
    final confirmed = await showObsidianConfirmDialog(
      context: context,
      title: isSoloOwner ? '¿Cerrar ${org.name}?' : '¿Abandonar ${org.name}?',
      message: isSoloOwner
          ? 'Eres el único miembro de esta organización. Al salir se eliminará junto con sus clases y anuncios.'
          : 'Dejarás de tener acceso a tu pase QR y reservas en esta organización.',
      confirmLabel: isSoloOwner ? 'Eliminar club' : 'Abandonar',
      cancelLabel: 'Cancelar',
      icon: Icons.logout_rounded,
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(organizationRepositoryProvider).leaveOrganization(org.id);
      if (!mounted) return;
      _invalidateOrgScope(org.id);
      _selectOrg(null);
      showBrandedSnackBar(
        context,
        isSoloOwner ? '${org.name} eliminado' : 'Has salido de ${org.name}',
      );
    } catch (e) {
      if (!mounted) return;
      showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final myOrgsAsync = ref.watch(myOrganizationsProvider);
    final orgsList = myOrgsAsync.valueOrNull ?? const <OrganizationSummary>[];
    final hasOrgs = orgsList.isNotEmpty;
    final brand = BrandTheme.of(context);
    final selectedId = ref.watch(selectedOrganizationIdProvider);
    OrganizationSummary? activeOrg;
    if (hasOrgs && !_showShowcase) {
      activeOrg = orgsList.firstWhere(
        (o) => o.id == selectedId,
        orElse: () => orgsList.first,
      );
    }
    final activeBrand = activeOrg != null ? brandThemeFromOrganization(activeOrg) : brand;

    return Scaffold(
      appBar: AppBar(
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            'CarviGym Clubs & B2B',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        actions: [
          if (hasOrgs)
            IconButton(
              tooltip: _showShowcase ? 'Volver a mi Club' : 'Explorar Clubes y ROI B2B',
              icon: Icon(_showShowcase ? Icons.badge_rounded : Icons.explore_rounded),
              onPressed: () => setState(() => _showShowcase = !_showShowcase),
            ),
          PopupMenuButton<String>(
            tooltip: 'Acciones de club',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (v) {
              switch (v) {
                case 'join':
                  _openJoinDialog();
                case 'create':
                  _openCreateOrgSheet();
                case 'quote':
                  _openQuoteSheet();
                case 'toggle_showcase':
                  setState(() => _showShowcase = !_showShowcase);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'join',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.qr_code_rounded, size: 20),
                  title: Text('Unirse con código'),
                ),
              ),
              const PopupMenuItem(
                value: 'create',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.add_business_rounded, size: 20),
                  title: Text('Crear Gimnasio o Empresa'),
                ),
              ),
              const PopupMenuItem(
                value: 'quote',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.request_quote_rounded, size: 20),
                  title: Text('Solicitar presupuesto B2B'),
                ),
              ),
              if (hasOrgs)
                PopupMenuItem(
                  value: 'toggle_showcase',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      _showShowcase ? Icons.badge_rounded : Icons.explore_rounded,
                      size: 20,
                    ),
                    title: Text(_showShowcase ? 'Volver a mi Club' : 'Explorar & ROI B2B'),
                  ),
                ),
            ],
          ),
        ],
      ),
      body: HeroAtmosphere(
        primaryColor: activeBrand.primary,
        secondaryColor: activeBrand.secondary,
        child: RefreshIndicator(
          color: activeBrand.primary,
          backgroundColor: AppTheme.card,
          onRefresh: _refresh,
          child: myOrgsAsync.when(
            loading: () => const ClubSkeleton(),
            error: (e, _) => ErrorState(apiErrorMessage(e), onRetry: _refresh),
            data: (orgs) {
              if (orgs.isEmpty || _showShowcase) {
                _schedulePublicStomp(null);
                return _buildCommercialShowcase();
              }
              final activeId = (selectedId != null && orgs.any((o) => o.id == selectedId))
                  ? selectedId
                  : orgs.first.id;
              _schedulePublicStomp(activeId);
              return _buildMemberAndClubView(orgs, activeId);
            },
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ ACTIVE MEMBER / CLUB VIEW

  Widget _buildMemberAndClubView(List<OrganizationSummary> orgs, int activeId) {
    final brand = BrandTheme.of(context);
    final detailAsync = ref.watch(organizationDetailProvider(activeId));
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isWide = screenWidth >= 960;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
      children: [
        SizedBox(
          width: double.infinity,
          child: ResponsiveContainer.dashboard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Organization selector strip
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final o in orgs) ...[
                        Builder(
                          builder: (ctx) {
                            final active = o.id == activeId;
                            final chipBrand = brandThemeFromOrganization(o);
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                selectedColor: chipBrand.primary,
                                avatar: Icon(
                                  SpanishLabels.orgTypeIcon(o.orgType),
                                  size: 16,
                                  color: active ? chipBrand.onPrimary : chipBrand.primary,
                                ),
                                label: Text(
                                  o.name,
                                  style: TextStyle(
                                    color: active ? chipBrand.onPrimary : AppTheme.textPrimary,
                                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                  ),
                                ),
                                selected: active,
                                onSelected: (_) => _selectOrg(o.id),
                              ),
                            );
                          },
                        ),
                      ],
                      ActionChip(
                        avatar: Icon(Icons.add_rounded, size: 16, color: brand.secondary),
                        label: const Text('Nuevo Club / Empresa'),
                        onPressed: _openCreateOrgSheet,
                      ),
                      const SizedBox(width: 8),
                      ActionChip(
                        avatar: const Icon(Icons.explore_rounded, size: 16, color: AppTheme.success),
                        label: const Text('Explorar & ROI'),
                        onPressed: () => setState(() => _showShowcase = true),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                detailAsync.when(
                  loading: () => const ClubSkeleton(padding: EdgeInsets.zero),
                  error: (e, _) => ErrorState(
                    apiErrorMessage(e),
                    onRetry: () => ref.invalidate(organizationDetailProvider(activeId)),
                  ),
                  data: (detail) {
                    final org = detail.organization;
                    final clubBrand = brandThemeFromOrganization(org);
                    final scopedTheme = AppTheme.buildDarkTheme(brand: clubBrand);

                    return Theme(
                      data: scopedTheme,
                      child: _buildClubDetailBody(detail, clubBrand, isWide: isWide),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildClubDetailBody(
    OrganizationDetail detail,
    BrandTheme clubBrand, {
    required bool isWide,
  }) {
    final org = detail.organization;
    final effectiveAnnouncements = detail.announcements;
    final urgentBanner = _buildUrgentAnnouncementBanner(org, effectiveAnnouncements, clubBrand);
    final waiverBanner = _buildWaiverStatusBanner(org, clubBrand);
    final headerCard = _buildClubHeaderCard(detail, clubBrand);
    final passCard = _buildQrPassCard(detail, clubBrand);
    final coachingSection = detail.myCoachingPlan != null
        ? _buildMyCoachingPlanCard(org, detail.myCoachingPlan!, clubBrand)
        : const SizedBox.shrink();
    final announcementsSection = _buildAnnouncementsSection(org, effectiveAnnouncements, clubBrand);
    final classesSection = _buildClassesSection(detail, clubBrand);
    final privacySection = _buildPrivacyAndDepartmentSection(org, clubBrand);
    final challengesSection = _buildOrgChallengesSection(org, clubBrand);
    final leaderboardSection = _buildLeaderboardSection(detail, clubBrand);

    final leaveBtn = Padding(
      padding: const EdgeInsets.only(top: 16),
      child: OutlinedButton.icon(
        onPressed: _busy ? null : () => _leaveOrganization(org),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppTheme.error,
          side: BorderSide(color: AppTheme.error.withValues(alpha: 0.45)),
        ),
        icon: const Icon(Icons.logout_rounded, size: 18),
        label: Text(
          org.myRole == 'OWNER' && org.memberCount <= 1
              ? 'Cerrar y eliminar este club'
              : 'Abandonar organización',
        ),
      ),
    );

    if (isWide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          urgentBanner,
          waiverBanner,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 6, child: headerCard),
              const SizedBox(width: 16),
              Expanded(flex: 5, child: passCard),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 6,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    coachingSection,
                    announcementsSection,
                    classesSection,
                    challengesSection,
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    privacySection,
                    leaderboardSection,
                    leaveBtn,
                  ],
                ),
              ),
            ],
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        urgentBanner,
        waiverBanner,
        headerCard,
        const SizedBox(height: 14),
        passCard,
        coachingSection,
        announcementsSection,
        classesSection,
        privacySection,
        challengesSection,
        leaderboardSection,
        leaveBtn,
      ],
    );
  }

  Widget _buildUrgentAnnouncementBanner(
    OrganizationSummary org,
    List<ClubAnnouncement> announcements,
    BrandTheme clubBrand,
  ) {
    ClubAnnouncement? urgent;
    for (final a in announcements) {
      final isRead = a.readByMe || _optimisticReadAnnIds.contains(a.id);
      if (a.isUrgent && !_dismissedUrgentIds.contains(a.id) && !isRead) {
        urgent = a;
        break;
      }
    }
    if (urgent == null) return const SizedBox.shrink();
    final ann = urgent;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        key: Key('club_urgent_announcement_${ann.id}'),
        glow: AppTheme.error,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const _MiniTag(label: 'AVISO URGENTE', color: AppTheme.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    ann.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                  ),
                ),
                IconButton(
                  tooltip: 'Descartar aviso urgente',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _dismissedUrgentIds.add(ann.id)),
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              ann.content,
              style: const TextStyle(fontSize: 12.5, color: AppTheme.textSecondary, height: 1.35),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: ElevatedButton.icon(
                onPressed: () => _markAnnouncementRead(org.id, ann, dismissUrgent: true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.error,
                  foregroundColor: pickOnColor(AppTheme.error),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                ),
                icon: const Icon(Icons.done_all_rounded, size: 16),
                label: const Text('Entendido · Marcar leído', style: TextStyle(fontSize: 12)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWaiverStatusBanner(OrganizationSummary org, BrandTheme clubBrand) {
    final shouldWatchWaiver =
        org.requireWaiverForAccess || (org.myParqClearanceStatus?.trim().isNotEmpty ?? false);
    if (!shouldWatchWaiver) return const SizedBox.shrink();
    final waiverAsync = ref.watch(currentWaiverProvider(org.id));
    final waiver = waiverAsync.valueOrNull;
    if (waiver == null) {
      if (waiverAsync.hasError && org.requireWaiverForAccess) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AppCard(
            key: const Key('club_waiver_error_banner'),
            glow: AppTheme.warning,
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const Icon(Icons.health_and_safety_rounded, color: AppTheme.warning, size: 20),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Este club exige Waiver & PAR-Q+ firmado para acceder.',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton(
                  onPressed: _busy ? null : () => _fetchAndOpenWaiverSignSheet(org, clubBrand),
                  child: const Text('Cargar'),
                ),
              ],
            ),
          ),
        );
      }
      return const SizedBox.shrink();
    }

    if (!waiver.mySignedCurrentVersion) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: AppCard(
          key: const Key('club_waiver_required_banner'),
          glow: AppTheme.warning,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.health_and_safety_rounded, color: AppTheme.warning, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Waiver Digital & PAR-Q+ (v${waiver.versionNumber})',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                        ),
                        Text(
                          waiver.myAcceptance != null
                              ? 'Tu club ha publicado una nueva versión del consentimiento legal y cuestionario de salud.'
                              : 'Completa el consentimiento digital, cuestionario PAR-Q+ y contacto de emergencia (ICE).',
                          style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _busy ? null : () => _openWaiverSignSheet(org, waiver, clubBrand),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.warning,
                    foregroundColor: pickOnColor(AppTheme.warning),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  ),
                  icon: const Icon(Icons.draw_rounded, size: 17),
                  label: const Text('Firmar Waiver & PAR-Q+'),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final acceptance = waiver.myAcceptance;
    final status = org.myParqClearanceStatus ??
        ((acceptance?.parqFlagged ?? false) ? 'MEDICAL_REVIEW_REQUIRED' : 'CLEARED');
    final needsMedical = status.toUpperCase() == 'MEDICAL_REVIEW_REQUIRED' ||
        status.toUpperCase() == 'RESTRICTED';
    final badgeColor = parqClearanceColor(status);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        key: const Key('club_waiver_signed_badge'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        glow: needsMedical ? AppTheme.warning : null,
        child: Row(
          children: [
            Icon(
              needsMedical ? Icons.medical_information_rounded : Icons.verified_user_rounded,
              size: 18,
              color: badgeColor,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Waiver v${waiver.versionNumber} firmado · ${parqClearanceLabel(status)}',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
            TextButton(
              onPressed: _busy ? null : () => _openWaiverSignSheet(org, waiver, clubBrand),
              child: const Text('Revisar', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildClubHeaderCard(OrganizationDetail detail, BrandTheme clubBrand) {
    final org = detail.organization;
    final occColor = detail.occupancyPercent >= 85
        ? AppTheme.error
        : detail.occupancyPercent >= 60
            ? AppTheme.warning
            : AppTheme.success;
    final tierLabel = SpanishLabels.subscriptionTierLabel(org.effectiveTier).toUpperCase();
    final typeLabel = SpanishLabels.orgTypeLabel(org.orgType).toUpperCase();

    return AppCard(
      variant: AppCardVariant.hero,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: clubBrand.primary.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: clubBrand.primary.withValues(alpha: 0.7)),
                  ),
                  child: Text(
                    org.isCorporate ? 'BIENESTAR CORPORATIVO · $tierLabel' : '$typeLabel · $tierLabel',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                      color: clubBrand.primary,
                    ),
                  ),
                ),
                if (org.isDemo)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppTheme.warning.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTheme.warning),
                    ),
                    child: const Text(
                      'DEMO SANDBOX',
                      style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: AppTheme.warning),
                    ),
                  ),
                if (org.inviteCode.trim().isNotEmpty)
                  InkWell(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: org.inviteCode));
                      AppTheme.tap();
                      showBrandedSnackBar(
                        context,
                        'Código ${org.inviteCode} copiado para invitar',
                        backgroundColor: clubBrand.primary,
                      );
                    },
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            org.inviteCode,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 11,
                              color: clubBrand.secondary,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(Icons.copy_rounded, size: 13, color: clubBrand.secondary),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              ClubLogoAvatar(
                logoUrl: org.logoUrl,
                orgType: org.orgType,
                size: 46,
                radius: 14,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      org.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.display(28),
                    ),
                    if (org.tagline != null && org.tagline!.trim().isNotEmpty)
                      Text(
                        org.tagline!.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: clubBrand.secondary, fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (org.city != null || org.description != null) ...[
            const SizedBox(height: 6),
            Text(
              org.description ?? '${org.city ?? ''} ${org.address ?? ''}'.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12.5, height: 1.35),
            ),
          ],
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _clubStat(
                    'AFORO EN VIVO',
                    '${org.currentOccupancy}/${org.maxCapacity}',
                    '${detail.occupancyPercent}% ocupado',
                    occColor,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _clubStat(
                    'ACCESOS HOY',
                    '${detail.checkInsToday}',
                    '${org.memberCount} ${SpanishLabels.memberPluralLabel(org.orgType).toLowerCase()}',
                    clubBrand.secondary,
                  ),
                ),
              ],
            ),
          ),
          if (org.isOperationalStaff) ...[
            const SizedBox(height: 12),
            GradientButton(
              label: 'Abrir Panel B2B Dirección & Coaches',
              icon: Icons.dashboard_customize_rounded,
              height: 50,
              onPressed: () => context.push('/club/${org.id}/b2b'),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ActionChip(
                  avatar: Icon(Icons.qr_code_scanner_rounded, size: 16, color: clubBrand.secondary),
                  label: const Text('Quiosco Recepción'),
                  onPressed: () => context.push('/club/${org.id}/kiosk'),
                ),
                ActionChip(
                  avatar: Icon(Icons.tv_rounded, size: 16, color: clubBrand.primary),
                  label: const Text('TV Wallboard'),
                  onPressed: () => context.push('/club/${org.id}/wallboard'),
                ),
                ActionChip(
                  avatar: _exportingPoster
                      ? const AppSpinner(size: 14, strokeWidth: 2)
                      : Icon(Icons.qr_code_2_rounded, size: 16, color: clubBrand.secondary),
                  label: const Text('Póster QR'),
                  onPressed: _busy ? null : () => _exportQrPoster(org, clubBrand),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildQrPassCard(OrganizationDetail detail, BrandTheme clubBrand) {
    final org = detail.organization;
    final statusLabel = SpanishLabels.membershipStatusLabel(org.myMembershipStatus);
    final statusColor = SpanishLabels.membershipStatusColor(org.myMembershipStatus);
    final roleLabel = SpanishLabels.roleLabel(org.myRole, orgType: org.orgType);
    final ptCredits = org.myPtCreditsRemaining;

    void openFullPass() {
      AppTheme.tap();
      MemberPassSheet.show(
        context,
        org: org,
        occupancyPercent: detail.occupancyPercent,
        onCheckIn: _busy ? null : () => _selfCheckIn(org.id, org: org, clubBrand: clubBrand),
      );
    }

    return AppCard(
      glow: clubBrand.primary,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PASE DE ACCESO DIGITAL QR',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.label.copyWith(color: clubBrand.secondary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      org.myPlanName ?? 'Plan Ilimitado',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _MiniTag(label: statusLabel, color: statusColor),
                        _MiniTag(label: roleLabel, color: clubBrand.secondary),
                        if (org.myDepartment != null && org.myDepartment!.isNotEmpty)
                          _MiniTag(label: org.myDepartment!, color: clubBrand.primary),
                      ],
                    ),
                  ],
                ),
              ),
              if (org.myQrPayload != null && org.myQrPayload!.isNotEmpty) ...[
                const SizedBox(width: 10),
                InkWell(
                  onTap: openFullPass,
                  borderRadius: BorderRadius.circular(14),
                  child: Tooltip(
                    message: 'Tocar para ampliar Pase QR',
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: clubBrand.primary, width: 1.5),
                      ),
                      child: QrImageView(
                        data: org.myQrPayload!,
                        version: QrVersions.auto,
                        size: 76,
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _selfCheckIn(org.id, org: org, clubBrand: clubBrand),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: clubBrand.primary,
                    foregroundColor: clubBrand.onPrimary,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  ),
                  icon: const Icon(Icons.login_rounded, size: 18),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Fichar entrada ahora (Check-in QR)'),
                  ),
                ),
              ),
              if (org.myQrPayload != null && org.myQrPayload!.isNotEmpty) ...[
                const SizedBox(width: 8),
                Tooltip(
                  message: 'Ampliar Pase QR',
                  child: OutlinedButton(
                    onPressed: openFullPass,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    ),
                    child: const Icon(Icons.open_in_full_rounded, size: 18),
                  ),
                ),
              ],
            ],
          ),
          if (!org.isCorporate || ptCredits > 0) ...[
            const SizedBox(height: 10),
            // PT Session Balance pill (clickable to open active packs & history sheet)
            InkWell(
              key: const Key('club_pt_balance_pill'),
              onTap: () {
                AppTheme.tap();
                showMyPtPacksSheet(context, org: org);
              },
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: clubBrand.secondary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: clubBrand.secondary.withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.fitness_center_rounded, size: 16, color: clubBrand.secondary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Mis sesiones PT: $ptCredits disponibles',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: ptCredits > 0 ? clubBrand.secondary : AppTheme.textSecondary,
                        ),
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, size: 18, color: clubBrand.secondary),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMyCoachingPlanCard(
    OrganizationSummary org,
    MyCoachingPlan plan,
    BrandTheme clubBrand,
  ) {
    final hasAnyPlan = plan.hasAssignedCoach ||
        plan.assignedRoutines.isNotEmpty ||
        plan.sharedNotes.isNotEmpty ||
        plan.recentNudges.isNotEmpty ||
        plan.targetWorkoutsPerWeek != null;
    if (!hasAnyPlan) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Mi Entrenador & Plan'),
        AppCard(
          glow: clubBrand.secondary,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (plan.hasAssignedCoach)
                Row(
                  children: [
                    AvatarWidget(
                      imageUrl: plan.coachAvatarUrl,
                      name: plan.coachName ?? 'Coach',
                      radius: 22,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            plan.coachName ?? 'Tu Entrenador',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                          ),
                          Text(
                            plan.coachSpecialty ?? 'Entrenador asignado',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => context.push('/chat/${plan.coachUserId}'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      ),
                      icon: Icon(Icons.chat_bubble_outline_rounded, size: 15, color: clubBrand.secondary),
                      label: const Text('Chat', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              if (plan.targetWorkoutsPerWeek != null ||
                  plan.targetCalories != null ||
                  plan.targetProteinG != null ||
                  plan.bodyGoalSummary != null) ...[
                if (plan.hasAssignedCoach) const SizedBox(height: 12),
                if (plan.bodyGoalSummary != null && plan.bodyGoalSummary!.isNotEmpty) ...[
                  Text(
                    plan.bodyGoalSummary!,
                    style: const TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                  ),
                  const SizedBox(height: 8),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (plan.targetWorkoutsPerWeek != null)
                      _MiniTag(
                        label: 'Meta: ${plan.targetWorkoutsPerWeek} días/sem',
                        color: clubBrand.primary,
                      ),
                    if (plan.targetWeightKg != null)
                      _MiniTag(
                        label: 'Peso: ${plan.targetWeightKg!.toStringAsFixed(1)} kg',
                        color: clubBrand.secondary,
                      ),
                    if (plan.targetCalories != null)
                      _MiniTag(label: '${plan.targetCalories} kcal', color: AppTheme.warning),
                    if (plan.targetProteinG != null)
                      _MiniTag(label: '${plan.targetProteinG} g prot.', color: AppTheme.success),
                  ],
                ),
              ],
              if (plan.assignedRoutines.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text('RUTINAS ASIGNADAS', style: AppTheme.label),
                const SizedBox(height: 6),
                for (final r in plan.assignedRoutines.take(3))
                  InkWell(
                    onTap: () => context.push('/routines/${r.routine.id}'),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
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
                              Expanded(
                                child: Text(
                                  r.routine.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                ),
                              ),
                              Text(
                                '${r.completedThisWeek}/${r.targetDaysPerWeek} sem · ${r.weeklyAdherencePct}%',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: clubBrand.secondary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          AnimatedProgressBar(
                            value: (r.weeklyAdherencePct / 100.0).clamp(0.0, 1.0),
                            height: 6,
                            color: clubBrand.primary,
                            trackColor: AppTheme.card,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
              if (plan.sharedNotes.isNotEmpty) ...[
                const SizedBox(height: 4),
                const Text('NOTAS DE TU COACH', style: AppTheme.label),
                const SizedBox(height: 6),
                for (final n in plan.sharedNotes.take(2))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.sticky_note_2_rounded,
                          size: 15,
                          color: SpanishLabels.noteCategoryColor(n.category),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${SpanishLabels.noteCategoryLabel(n.category)}: ${n.content}',
                            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              if (plan.recentNudges.isNotEmpty) ...[
                const SizedBox(height: 6),
                const Text('MENSAJES DE TU ENTRENADOR', style: AppTheme.label),
                const SizedBox(height: 6),
                for (final nudge in plan.recentNudges.take(2))
                  Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: clubBrand.secondary.withValues(alpha: 0.35)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _MiniTag(
                              label: SpanishLabels.nudgeTypeLabel(nudge.nudgeType),
                              color: clubBrand.secondary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                nudge.senderName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          nudge.message,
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
    );
  }

  String _announcementCategoryLabel(String cat) => switch (cat.toUpperCase()) {
        'GENERAL' => 'General',
        'SCHEDULE' || 'HORARIO' => 'Horarios',
        'EVENT' || 'EVENTS' || 'EVENTO' => 'Eventos',
        'MAINTENANCE' || 'MANTENIMIENTO' => 'Mantenimiento',
        'PROMO' || 'OFFER' => 'Promociones',
        'WELLNESS' => 'Bienestar',
        'CHALLENGE' || 'RETO' => 'Retos',
        _ => cat,
      };

  Widget _buildAnnouncementsSection(
    OrganizationSummary org,
    List<ClubAnnouncement> announcements,
    BrandTheme clubBrand,
  ) {
    if (announcements.isEmpty) return const SizedBox.shrink();
    final categories = <String>{
      for (final a in announcements)
        if (a.category.trim().isNotEmpty) a.category.trim().toUpperCase(),
    }.toList()
      ..sort();
    final activeFilter =
        _annCategoryFilter == 'ALL' || categories.contains(_annCategoryFilter)
            ? _annCategoryFilter
            : 'ALL';
    final filtered = activeFilter == 'ALL'
        ? announcements
        : announcements
            .where((a) => a.category.trim().toUpperCase() == activeFilter)
            .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Tablón del Club'),
        if (categories.length > 1) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text('Todas (${announcements.length})'),
                      selected: activeFilter == 'ALL',
                      onSelected: (_) => setState(() => _annCategoryFilter = 'ALL'),
                    ),
                  ),
                  for (final cat in categories)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(_announcementCategoryLabel(cat)),
                        selected: activeFilter == cat,
                        onSelected: (_) => setState(() => _annCategoryFilter = cat),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
        for (final ann in filtered.take(5)) ...[
          Builder(
            builder: (context) {
              final isRead = ann.readByMe || _optimisticReadAnnIds.contains(ann.id);
              final prioColor = ann.isUrgent
                  ? AppTheme.error
                  : (ann.isImportant ? AppTheme.warning : clubBrand.secondary);
              return AppCard(
                padding: const EdgeInsets.all(14),
                glow: ann.isUrgent ? AppTheme.error : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (ann.pinned)
                          const Padding(
                            padding: EdgeInsets.only(right: 6),
                            child: Icon(Icons.push_pin_rounded, size: 14, color: AppTheme.warning),
                          ),
                        Expanded(
                          child: Text(
                            ann.title,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                          ),
                        ),
                        if (ann.isUrgent)
                          const _MiniTag(label: 'URGENTE', color: AppTheme.error)
                        else if (ann.isImportant)
                          const _MiniTag(label: 'IMPORTANTE', color: AppTheme.warning),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      ann.content,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.textSecondary,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (ann.category.trim().isNotEmpty)
                              _MiniTag(
                                label: _announcementCategoryLabel(ann.category),
                                color: prioColor,
                              ),
                            if (ann.audienceScope == 'DEPARTMENT' &&
                                ann.targetDepartment?.isNotEmpty == true)
                              _MiniTag(
                                label: ann.targetDepartment!,
                                color: clubBrand.primary,
                              ),
                          ],
                        ),
                        if (isRead)
                          const _MiniTag(label: 'Leído ✓', color: AppTheme.success)
                        else
                          TextButton.icon(
                            key: Key('club_mark_ann_read_${ann.id}'),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            ),
                            onPressed: () => _markAnnouncementRead(org.id, ann),
                            icon: const Icon(Icons.done_rounded, size: 15),
                            label: const Text('Marcar leído', style: TextStyle(fontSize: 11.5)),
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
    );
  }

  Widget _buildClassesSection(OrganizationDetail detail, BrandTheme clubBrand) {
    final org = detail.organization;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Clases dirigidas y reservas'),
        if (detail.upcomingClasses.isEmpty)
          const AppCard(
            child: Text(
              'No hay clases programadas en las próximas horas.',
              style: TextStyle(color: AppTheme.textSecondary),
            ),
          )
        else
          for (final cls in detail.upcomingClasses)
            AppCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: clubBrand.primary.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          DateFormat('EEE d · HH:mm', 'es').format(cls.startTime).toUpperCase(),
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: clubBrand.secondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${cls.durationMinutes} min · ${cls.room ?? 'Sala Principal'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${cls.confirmedCount}/${cls.capacity}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                          color: cls.full ? AppTheme.warning : AppTheme.success,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          cls.title,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _MiniTag(
                        label: SpanishLabels.classCategoryLabel(cls.category),
                        color: SpanishLabels.classCategoryColor(cls.category),
                      ),
                    ],
                  ),
                  Text(
                    'Entrenador: ${cls.coachName}',
                    style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  ),
                  if (cls.description != null && cls.description!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      cls.description!,
                      style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                    ),
                  ],
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (cls.myBookingStatus == 'CONFIRMED')
                          const Chip(
                            avatar: Icon(Icons.check_circle_rounded, size: 15, color: AppTheme.success),
                            label: Text('Plaza confirmada'),
                          )
                        else if (cls.myBookingStatus == 'WAITLISTED')
                          const Chip(
                            avatar: Icon(Icons.hourglass_top_rounded, size: 15, color: AppTheme.warning),
                            label: Text('En lista de espera'),
                          )
                        else if (cls.isAttended)
                          Chip(
                            backgroundColor: AppTheme.success.withValues(alpha: 0.16),
                            side: BorderSide(color: AppTheme.success.withValues(alpha: 0.55)),
                            avatar: const Icon(Icons.verified_rounded, size: 15, color: AppTheme.success),
                            label: const Text(
                              'Asistencia confirmada',
                              style: TextStyle(color: AppTheme.success, fontWeight: FontWeight.w700),
                            ),
                          )
                        else if (cls.isNoShow)
                          Chip(
                            backgroundColor: AppTheme.warning.withValues(alpha: 0.14),
                            side: BorderSide(color: AppTheme.warning.withValues(alpha: 0.5)),
                            avatar: const Icon(Icons.event_busy_rounded, size: 15, color: AppTheme.warning),
                            label: const Text(
                              'Falta registrada',
                              style: TextStyle(color: AppTheme.warning, fontWeight: FontWeight.w700),
                            ),
                          ),
                        if (!cls.isAttendanceFinalized)
                          cls.isBooked
                              ? OutlinedButton(
                                  onPressed: _busy ? null : () => _toggleBooking(org.id, cls),
                                  child: const Text('Cancelar'),
                                )
                              : ElevatedButton(
                                  onPressed: _busy ? null : () => _toggleBooking(org.id, cls),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: cls.full ? AppTheme.warning : clubBrand.primary,
                                    foregroundColor: cls.full
                                        ? pickOnColor(AppTheme.warning)
                                        : clubBrand.onPrimary,
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                  ),
                                  child: Text(cls.full ? 'Lista de espera' : 'Reservar plaza'),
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

  Widget _buildPrivacyAndDepartmentSection(OrganizationSummary org, BrandTheme clubBrand) {
    final deptAsync = org.isCorporate ? ref.watch(departmentLeaderboardProvider(org.id)) : null;
    final showDeptRow =
        org.isCorporate || (org.defaultDepartments?.trim().isNotEmpty ?? false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          org.isCorporate ? 'Privacidad RGPD y Departamento' : 'Privacidad y Consentimiento RGPD',
        ),
        AppCard(
          glow: (org.myShareWellnessAggregate || org.myShareWellnessWithCoach)
              ? AppTheme.success
              : null,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Material(
                type: MaterialType.transparency,
                child: SwitchListTile(
                  key: const Key('club_rgpd_aggregate_switch'),
                  contentPadding: EdgeInsets.zero,
                  value: org.myShareWellnessAggregate,
                  onChanged: _busy ? null : (v) => _updateGdprConsent(org, v),
                  title: Text(
                    org.isCorporate
                        ? 'Compartir bienestar agregado con RRHH (RGPD)'
                        : 'Compartir bienestar agregado con el club (RGPD)',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                  ),
                  subtitle: const Text(
                    'Solo estadísticas anónimas por departamento con mínimo 5 personas (k-anonimato). Nunca se muestran datos individuales.',
                    style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                  ),
                ),
              ),
              const Divider(height: 12),
              Material(
                type: MaterialType.transparency,
                child: SwitchListTile(
                  key: const Key('club_rgpd_coach_switch'),
                  contentPadding: EdgeInsets.zero,
                  value: org.myShareWellnessWithCoach,
                  onChanged: _busy ? null : (v) => _updateCoachWellnessConsent(org, v),
                  title: const Text(
                    'Compartir telemetría Wellness con mi entrenador (RGPD)',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                  ),
                  subtitle: const Text(
                    'Permite a tu coach consultar sueño, estrés, energía y medidas corporales en tu Dossier 360°.',
                    style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                  ),
                ),
              ),
              if (showDeptRow) ...[
                const Divider(height: 16),
                Row(
                  children: [
                    Icon(Icons.groups_rounded, size: 18, color: clubBrand.secondary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Tu departamento: ${org.myDepartment?.isNotEmpty == true ? org.myDepartment! : 'Sin asignar'}',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                    TextButton(
                      onPressed: _busy ? null : () => _editMyDepartment(org),
                      child: const Text('Cambiar'),
                    ),
                  ],
                ),
              ],
              if (!org.requireWaiverForAccess &&
                  (org.myParqClearanceStatus?.trim().isEmpty ?? true)) ...[
                const Divider(height: 16),
                Row(
                  children: [
                    Icon(Icons.health_and_safety_rounded, size: 18, color: clubBrand.primary),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Waiver Digital, PAR-Q+ y contacto ICE',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                    TextButton(
                      key: const Key('club_open_optional_waiver_btn'),
                      onPressed: _busy
                          ? null
                          : () => _fetchAndOpenWaiverSignSheet(org, clubBrand),
                      child: const Text('Firmar'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (deptAsync != null)
          deptAsync.when(
            loading: () => const SizedBox.shrink(),
            error: (_, __) => const SizedBox.shrink(),
            data: (depts) {
              if (depts.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionHeader('Liga de Departamentos (30d)'),
                  AppCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        for (var i = 0; i < depts.length && i < 6; i++)
                          Padding(
                            padding: EdgeInsets.only(bottom: i == depts.length - 1 ? 0 : 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    SizedBox(
                                      width: 26,
                                      child: Text(
                                        '#${i + 1}',
                                        style: AppTheme.display(
                                          17,
                                          color: i < 3 ? AppTheme.warning : AppTheme.textSecondary,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: Text(
                                        depts[i].department,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                      ),
                                    ),
                                    Text(
                                      '${depts[i].participationPct.toStringAsFixed(0)}% activos',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: clubBrand.secondary,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                AnimatedProgressBar(
                                  value: (depts[i].participationPct / 100.0).clamp(0.0, 1.0),
                                  height: 6,
                                  color: clubBrand.primary,
                                  trackColor: AppTheme.surface,
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${depts[i].activeMembers}/${depts[i].members} activos · ${depts[i].totalWorkouts30d} entrenos',
                                  style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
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
      ],
    );
  }

  Widget _buildOrgChallengesSection(OrganizationSummary org, BrandTheme clubBrand) {
    final challengesAsync = ref.watch(orgChallengesProvider(org.id));
    return challengesAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (challenges) {
        if (challenges.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(org.isCorporate ? 'Retos Corporativos Activos' : 'Retos del Club'),
            for (final c in challenges.take(4))
              AppCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            c.title,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _MiniTag(
                          label: c.isDepartmentTeamMode ? 'Por departamentos' : 'Individual',
                          color: c.isDepartmentTeamMode ? AppTheme.success : clubBrand.secondary,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      c.description,
                      style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${c.participantCount} participantes${c.rewardXp != null ? ' · +${c.rewardXp} XP' : ''}',
                            style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                          ),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (c.isDepartmentTeamMode)
                                OutlinedButton.icon(
                                  onPressed: () => _openChallengeDepartmentStandings(org.id, c),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  ),
                                  icon: Icon(Icons.leaderboard_rounded, size: 15, color: clubBrand.secondary),
                                  label: const Text('Ranking deptos', style: TextStyle(fontSize: 12)),
                                ),
                              c.joined
                                  ? const _MiniTag(label: 'Inscrito', color: AppTheme.success)
                                  : ElevatedButton(
                                      onPressed: _busy ? null : () => _joinChallenge(org.id, c),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: clubBrand.primary,
                                        foregroundColor: clubBrand.onPrimary,
                                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                      ),
                                      child: const Text('Unirme al reto', style: TextStyle(fontSize: 12)),
                                    ),
                            ],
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
    );
  }

  Widget _buildLeaderboardSection(OrganizationDetail detail, BrandTheme clubBrand) {
    final org = detail.organization;
    if (detail.leaderboard.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          org.isCorporate
              ? 'Ranking Bienestar Interno (30d)'
              : 'Top ${SpanishLabels.memberPluralLabel(org.orgType)} (30d)',
        ),
        AppCard(
          child: Column(
            children: [
              for (final entry in detail.leaderboard.take(8))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 28,
                        child: Text(
                          '#${entry.position}',
                          style: AppTheme.display(
                            18,
                            color: entry.position <= 3 ? AppTheme.warning : AppTheme.textSecondary,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.me ? '${entry.displayName} (Tú)' : entry.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: entry.me ? clubBrand.secondary : AppTheme.textPrimary,
                              ),
                            ),
                            Text(
                              '${entry.workouts30d} entrenos · ${entry.checkIns30d} visitas${entry.avgFormScore != null ? ' · Spotter ${entry.avgFormScore}%' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${(entry.volume30d / 1000).toStringAsFixed(1)} t',
                        style: AppTheme.display(18, color: clubBrand.primary),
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

  // ------------------------------------------------------------------ COMMERCIAL SHOWCASE

  Widget _buildCommercialShowcase() {
    final directoryAsync = ref.watch(orgDirectoryProvider);
    final plansAsync = ref.watch(clubPlansProvider);
    final plans = (plansAsync.valueOrNull != null && plansAsync.valueOrNull!.isNotEmpty)
        ? plansAsync.valueOrNull!
        : _kDefaultPlans;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isWide = screenWidth >= 960;

    final heroBanner = _buildPitchHeroBanner();
    final roiCard = _buildDualRoiCard();

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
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
                      Expanded(flex: 6, child: heroBanner),
                      const SizedBox(width: 16),
                      Expanded(flex: 5, child: roiCard),
                    ],
                  )
                else ...[
                  heroBanner,
                  const SizedBox(height: 16),
                  roiCard,
                ],

                const SizedBox(height: 8),
                // SaaS Pricing Header + Billing Cycle Toggle
                const SectionHeader('Planes Licenciables B2B'),
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('Mensual'),
                        selected: !_annualPricing,
                        onSelected: (_) => setState(() => _annualPricing = false),
                      ),
                      ChoiceChip(
                        label: const Text('Anual -17%'),
                        selected: _annualPricing,
                        onSelected: (_) => setState(() => _annualPricing = true),
                      ),
                    ],
                  ),
                ),
                if (isWide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < plans.length; i++) ...[
                        if (i > 0) const SizedBox(width: 12),
                        Expanded(child: _pricingCardFromPlan(plans[i])),
                      ],
                    ],
                  )
                else
                  for (final p in plans) _pricingCardFromPlan(p),

                // Public Directory of Clubs
                directoryAsync.when(
                  loading: () => const SizedBox.shrink(),
                  error: (_, __) => const SizedBox.shrink(),
                  data: (dir) {
                    if (dir.isEmpty) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SectionHeader('Clubes y Empresas disponibles'),
                        for (final o in dir) _buildDirectoryCard(o),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPitchHeroBanner() => AppCard(
        variant: AppCardVariant.hero,
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppTheme.accent.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppTheme.accent),
              ),
              child: const Text(
                'CARVIGYM BUSINESS · CLUBS & EMPRESAS',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.accent,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text('El sistema operativo con IA para gimnasios y empresas', style: AppTheme.display(28)),
            const SizedBox(height: 8),
            const Text(
              'Acceso QR y quiosco en vivo, TV Wallboard, CRM 360° de entrenadores, Radar IA anti-abandono, '
              'Bienestar Corporativo RRHH con RGPD y Spotter IA bajo tu propia marca.',
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5, height: 1.4),
            ),
            const SizedBox(height: 16),
            GradientButton(
              label: 'Crear mi Gimnasio o Empresa',
              icon: Icons.add_business_rounded,
              onPressed: _busy ? null : _openCreateOrgSheet,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _openJoinDialog,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                    ),
                    icon: const Icon(Icons.qr_code_rounded, size: 17),
                    label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Tengo código')),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _createDemo('GYM'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                    ),
                    icon: const Icon(Icons.bolt_rounded, size: 17, color: AppTheme.accent),
                    label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Demo Club Pro')),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.business_center_rounded, size: 15, color: AppTheme.success),
                  label: const Text('Demo Empresa RRHH'),
                  onPressed: _busy ? null : () => _createDemo('CORPORATE'),
                ),
                ActionChip(
                  avatar: const Icon(Icons.fitness_center_rounded, size: 15, color: AppTheme.hot),
                  label: const Text('Demo Estudio PT'),
                  onPressed: _busy ? null : () => _createDemo('STUDIO'),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _buildDualRoiCard() {
    final brand = BrandTheme.of(context);
    // Gym Retention math — keep membersSavedPerMonth as double so small studios never collapse to 0!
    final monthlyLostBefore = _roiMembers * (_roiMonthlyChurnPct / 100.0);
    final membersSavedPerMonth = monthlyLostBefore * 0.28;
    final annualRevenueSaved = membersSavedPerMonth * _roiMonthlyFee * 12;
    final gymTierPrice = _roiMembers <= 100 ? 79 : (_roiMembers <= 500 ? 249 : 599);
    final gymRoiMultiple = gymTierPrice > 0 ? (annualRevenueSaved / (gymTierPrice * 12)) : 0.0;

    // Corporate HR Wellbeing math (conservative 18% absenteeism reduction at active engagement)
    final annualDaysSaved = _hrEmployees * _hrAbsentDaysPerYear * 0.18;
    final hrAnnualSavings = annualDaysSaved * _hrDailyCostEur;
    final hrTierPrice = _hrEmployees <= 100 ? 249 : 599;
    final hrRoiMultiple = hrTierPrice > 0 ? (hrAnnualSavings / (hrTierPrice * 12)) : 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Calculadora ROI para Directores'),
        AppCard(
          glow: _roiCorporateMode ? brand.secondary : AppTheme.success,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Mode toggle wrapped cleanly so it never overflows on 360px/1.25x
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Modo Gimnasio (Retención)'),
                    selected: !_roiCorporateMode,
                    onSelected: (_) => setState(() => _roiCorporateMode = false),
                  ),
                  ChoiceChip(
                    label: const Text('Modo Empresa RRHH (Absentismo & Bienestar)'),
                    selected: _roiCorporateMode,
                    onSelected: (_) => setState(() => _roiCorporateMode = true),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (!_roiCorporateMode) ...[
                _sliderHeader('Socios activos', '${_roiMembers.round()}', brand.secondary),
                Slider(
                  value: _roiMembers,
                  min: 15,
                  max: 1500,
                  divisions: 59,
                  onChanged: (v) => setState(() => _roiMembers = v),
                ),
                _sliderHeader('Cuota mensual media (€)', '${_roiMonthlyFee.round()} €', brand.primary),
                Slider(
                  value: _roiMonthlyFee,
                  min: 15,
                  max: 180,
                  divisions: 33,
                  onChanged: (v) => setState(() => _roiMonthlyFee = v),
                ),
                _sliderHeader(
                  'Tasa de bajas mensual actual',
                  '${_roiMonthlyChurnPct.toStringAsFixed(1)}%',
                  AppTheme.warning,
                ),
                Slider(
                  value: _roiMonthlyChurnPct,
                  min: 2.0,
                  max: 15.0,
                  divisions: 26,
                  onChanged: (v) => setState(() => _roiMonthlyChurnPct = v),
                ),
                const Divider(height: 18),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _clubStatAnimated(
                          label: 'INGRESOS PROTEGIDOS',
                          value: annualRevenueSaved,
                          prefix: '+',
                          suffix: ' €/año',
                          sub: '~${membersSavedPerMonth.toStringAsFixed(1)} bajas evitadas/mes',
                          color: AppTheme.success,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _clubStatAnimated(
                          label: 'RETORNO ESTIMADO',
                          value: gymRoiMultiple,
                          decimals: 1,
                          suffix: 'x ROI',
                          sub: 'Plan sugerido: $gymTierPrice €/mes',
                          color: brand.secondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                _sliderHeader('Plantilla cubierta', '${_hrEmployees.round()} emp.', brand.secondary),
                Slider(
                  value: _hrEmployees,
                  min: 20,
                  max: 2000,
                  divisions: 99,
                  onChanged: (v) => setState(() => _hrEmployees = v),
                ),
                _sliderHeader(
                  'Coste diario absentismo (€)',
                  '${_hrDailyCostEur.round()} €',
                  brand.primary,
                ),
                Slider(
                  value: _hrDailyCostEur,
                  min: 100,
                  max: 400,
                  divisions: 30,
                  onChanged: (v) => setState(() => _hrDailyCostEur = v),
                ),
                _sliderHeader(
                  'Días de baja / empleado / año',
                  _hrAbsentDaysPerYear.toStringAsFixed(1),
                  AppTheme.warning,
                ),
                Slider(
                  value: _hrAbsentDaysPerYear,
                  min: 4.0,
                  max: 18.0,
                  divisions: 28,
                  onChanged: (v) => setState(() => _hrAbsentDaysPerYear = v),
                ),
                const Divider(height: 18),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _clubStatAnimated(
                          label: 'AHORRO ANUAL RRHH',
                          value: hrAnnualSavings,
                          prefix: '+',
                          suffix: ' €/año',
                          sub: '~${annualDaysSaved.toStringAsFixed(0)} días recuperados/año',
                          color: AppTheme.success,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _clubStatAnimated(
                          label: 'RETORNO BIENESTAR',
                          value: hrRoiMultiple,
                          decimals: 1,
                          suffix: 'x ROI',
                          sub: 'Licencia est.: $hrTierPrice €/mes',
                          color: brand.secondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => _openQuoteSheet(
                    initialTier: (_roiCorporateMode ? _hrEmployees : _roiMembers) > 500
                        ? 'ENTERPRISE'
                        : 'PRO',
                  ),
                  icon: const Icon(Icons.request_quote_rounded, size: 17),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Solicitar presupuesto con este cálculo'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sliderHeader(String label, String value, Color color) => Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
          const SizedBox(width: 8),
          Text(value, style: AppTheme.display(20, color: color)),
        ],
      );

  Widget _pricingCardFromPlan(SubscriptionPlan plan) {
    final accent = SpanishLabels.subscriptionTierColor(plan.tier);
    final effectiveMonthly = _annualPricing
        ? (plan.annualPriceEur / 12.0)
        : plan.monthlyPriceEur;
    final priceLabel = '${effectiveMonthly.toStringAsFixed(0)} € / mes';
    final billingNote = _annualPricing
        ? 'Facturación anual (${plan.annualPriceEur.toStringAsFixed(0)} €/año · -${plan.annualSavingsPct}%)'
        : 'Sin permanencia · Hasta ${plan.maxMemberSeats} plazas y ${plan.maxStaffSeats} staff';

    return AppCard(
      glow: plan.recommended ? accent : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  plan.name.toUpperCase(),
                  style: AppTheme.label.copyWith(color: accent),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(priceLabel, style: AppTheme.display(22, color: AppTheme.textPrimary)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text(plan.tagline, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(billingNote, style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary)),
          const SizedBox(height: 10),
          for (final f in plan.featureLabels)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.check_circle_rounded, size: 15, color: accent),
                  const SizedBox(width: 8),
                  Expanded(child: Text(f, style: const TextStyle(fontSize: 12.5))),
                ],
              ),
            ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: plan.recommended
                ? GradientButton(
                    label: 'Solicitar Plan ${SpanishLabels.subscriptionTierLabel(plan.tier)}',
                    height: 44,
                    onPressed: () => _openQuoteSheet(initialTier: plan.tier),
                  )
                : OutlinedButton(
                    onPressed: () => _openQuoteSheet(initialTier: plan.tier),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('Solicitar presupuesto ${SpanishLabels.subscriptionTierLabel(plan.tier)}'),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildDirectoryCard(OrganizationSummary o) {
    final alreadyMember = o.myRole != null;
    final orgColor = parseHexColor(o.brandColor, fallback: SpanishLabels.orgTypeColor(o.orgType));
    final subtitleParts = <String>[
      SpanishLabels.orgTypeLabel(o.orgType),
      o.city ?? 'España',
      '${o.memberCount} ${SpanishLabels.memberPluralLabel(o.orgType).toLowerCase()}',
      if (o.inviteCode.trim().isNotEmpty) o.inviteCode.trim(),
    ];

    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          ClubLogoAvatar(
            logoUrl: o.logoUrl,
            orgType: o.orgType,
            accentColor: orgColor,
            size: 44,
            radius: 13,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  o.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                ),
                Text(
                  subtitleParts.join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (alreadyMember)
            OutlinedButton(
              onPressed: () {
                _selectOrg(o.id);
                setState(() => _showShowcase = false);
              },
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              ),
              child: const Text('Ya eres miembro', style: TextStyle(fontSize: 11.5)),
            )
          else
            ElevatedButton(
              onPressed: _busy ? null : () => _joinPublicOrg(o),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
              child: const Text('Unirme'),
            ),
        ],
      ),
    );
  }

  Widget _clubStatAnimated({
    required String label,
    required double value,
    required String sub,
    required Color color,
    String prefix = '',
    String suffix = '',
    int decimals = 0,
  }) =>
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.surface.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(16),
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
              style: AppTheme.label.copyWith(fontSize: 9.5),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: AnimatedCounter(
                value: value,
                prefix: prefix,
                suffix: suffix,
                decimals: decimals,
                duration: const Duration(milliseconds: 320),
                style: AppTheme.display(24, color: color),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
            ),
          ],
        ),
      );

  Widget _clubStat(String label, String value, String sub, Color color) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.surface.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(16),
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
              style: AppTheme.label.copyWith(fontSize: 9.5),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, maxLines: 1, style: AppTheme.display(24, color: color)),
            ),
            const SizedBox(height: 2),
            Text(
              sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
            ),
          ],
        ),
      );
}

class _MiniTag extends StatelessWidget {
  final String label;
  final Color color;
  const _MiniTag({required this.label, required this.color});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color),
        ),
      );
}

// ------------------------------------------------------------------ STATEFUL MODALS (ZERO LEAKED CONTROLLERS)

class _JoinOrganizationSheet extends StatefulWidget {
  const _JoinOrganizationSheet();

  @override
  State<_JoinOrganizationSheet> createState() => _JoinOrganizationSheetState();
}

class _JoinOrganizationSheetState extends State<_JoinOrganizationSheet> {
  final _codeCtrl = TextEditingController();
  final _deptCtrl = TextEditingController();
  String? _codeError;

  @override
  void dispose() {
    _codeCtrl.dispose();
    _deptCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final code = _codeCtrl.text.trim();
    if (code.length < 3) {
      setState(() => _codeError = 'Introduce un código de invitación válido');
      return;
    }
    final dept = _deptCtrl.text.trim();
    Navigator.of(context).pop((code: code, department: dept.isEmpty ? null : dept));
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
                'Unirse a un Club o Empresa',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _codeCtrl,
                textCapitalization: TextCapitalization.characters,
                onChanged: (_) {
                  if (_codeError != null) setState(() => _codeError = null);
                },
                decoration: InputDecoration(
                  labelText: 'Código de invitación',
                  hintText: 'Ej: GYM-7X9KP o CORP-A1B2C',
                  errorText: _codeError,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _deptCtrl,
                decoration: const InputDecoration(
                  labelText: 'Departamento (opcional · empresas)',
                  hintText: 'Ej: Ingeniería, Ventas, Diseño',
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancelar'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(onPressed: _submit, child: const Text('Unirme')),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}

class _DepartmentEditSheet extends StatefulWidget {
  final String initialDepartment;
  final List<String> suggestions;
  const _DepartmentEditSheet({required this.initialDepartment, required this.suggestions});

  @override
  State<_DepartmentEditSheet> createState() => _DepartmentEditSheetState();
}

class _DepartmentEditSheetState extends State<_DepartmentEditSheet> {
  late final TextEditingController _ctrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialDepartment);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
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
                'Tu departamento',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _ctrl,
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                decoration: InputDecoration(
                  labelText: 'Nombre del departamento',
                  hintText: 'Ej: Ingeniería, Producto, Ventas',
                  errorText: _error,
                ),
              ),
              if (widget.suggestions.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final s in widget.suggestions)
                      ActionChip(
                        label: Text(s),
                        onPressed: () => setState(() {
                          _ctrl.text = s;
                          _error = null;
                        }),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancelar'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () {
                        final val = _ctrl.text.trim();
                        if (val.length < 2) {
                          setState(() => _error = 'Introduce al menos 2 caracteres');
                          return;
                        }
                        Navigator.pop(context, val);
                      },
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

class _CreateOrganizationSheet extends ConsumerStatefulWidget {
  const _CreateOrganizationSheet();

  @override
  ConsumerState<_CreateOrganizationSheet> createState() => _CreateOrganizationSheetState();
}

class _CreateOrganizationSheetState extends ConsumerState<_CreateOrganizationSheet> {
  final _nameCtrl = TextEditingController();
  final _taglineCtrl = TextEditingController();
  final _cityCtrl = TextEditingController(text: 'Madrid');
  final _descCtrl = TextEditingController();
  final _feeCtrl = TextEditingController(text: '49.00');
  final _capCtrl = TextEditingController(text: '80');
  final _deptsCtrl = TextEditingController(text: 'Ingeniería, Producto, Ventas, Operaciones');

  String _orgType = 'GYM';
  String _tier = 'PRO';
  String _billingCycle = 'ANNUAL';
  String _brandColor = '#7C5CFF';
  String _secondaryColor = '#00D9FF';
  bool _submitting = false;

  String? _nameError;
  String? _feeError;
  String? _capError;
  String? _submitError;

  static const _swatches = ['#7C5CFF', '#00D9FF', '#22D39B', '#FF4D8D', '#FF8A00', '#FFC53D'];

  @override
  void dispose() {
    _nameCtrl.dispose();
    _taglineCtrl.dispose();
    _cityCtrl.dispose();
    _descCtrl.dispose();
    _feeCtrl.dispose();
    _capCtrl.dispose();
    _deptsCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    final fee = double.tryParse(_feeCtrl.text.trim().replaceAll(',', '.'));
    final cap = int.tryParse(_capCtrl.text.trim());

    setState(() {
      _nameError = name.length < 2 ? 'El nombre debe tener al menos 2 caracteres' : null;
      _feeError = (fee == null || fee < 0 || fee > 5000) ? 'Introduce un importe entre 0 y 5000' : null;
      _capError = (cap == null || cap < 5 || cap > 2000) ? 'Aforo entre 5 y 2000' : null;
      _submitError = null;
    });

    if (_nameError != null || _feeError != null || _capError != null) return;

    setState(() => _submitting = true);
    try {
      final created = await ref.read(organizationRepositoryProvider).createOrganization(
            name: name,
            orgType: _orgType,
            tagline: _taglineCtrl.text.trim(),
            city: _cityCtrl.text.trim(),
            description: _descCtrl.text.trim(),
            brandColor: _brandColor,
            secondaryColor: _secondaryColor,
            subscriptionTier: _tier,
            billingCycle: _billingCycle,
            defaultDepartments: _orgType == 'CORPORATE' ? _deptsCtrl.text.trim() : null,
            maxCapacity: cap!,
            monthlyFeeEur: fee!,
          );
      if (!mounted) return;
      Navigator.of(context).pop(created);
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
              const Text(
                'Lanza tu Club o Programa Corporativo',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
              ),
                const SizedBox(height: 4),
                const Text(
                  'Acceso QR, Quiosco, TV Wallboard, Radar IA anti-abandono y CRM 360° de entrenadores.',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 14),
                const Text('Tipo de organización', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final t in const ['GYM', 'CORPORATE', 'STUDIO', 'CHAIN'])
                      ChoiceChip(
                        avatar: Icon(SpanishLabels.orgTypeIcon(t), size: 15),
                        label: Text(SpanishLabels.orgTypeLabel(t)),
                        selected: _orgType == t,
                        onSelected: (_) => setState(() {
                          _orgType = t;
                          _feeCtrl.text = switch (t) {
                            'CORPORATE' => '18.00',
                            'STUDIO' => '120.00',
                            'CHAIN' => '59.00',
                            _ => '49.00',
                          };
                          if (t == 'CHAIN' || t == 'CORPORATE') _tier = 'ENTERPRISE';
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _nameCtrl,
                  decoration: InputDecoration(
                    labelText: _orgType == 'CORPORATE' ? 'Nombre de la empresa' : 'Nombre del centro',
                    hintText: _orgType == 'CORPORATE' ? 'Ej: Acme Tech Wellness' : 'Ej: Titan Arena Madrid',
                    errorText: _nameError,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _taglineCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Eslogan / Tagline (opcional)',
                    hintText: 'Ej: Entrena con ciencia y comunidad',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _cityCtrl,
                        decoration: const InputDecoration(labelText: 'Ciudad'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _feeCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: _orgType == 'CORPORATE' ? 'Presupuesto emp. €' : 'Cuota €/mes',
                          errorText: _feeError,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _capCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Aforo máximo simultáneo',
                    errorText: _capError,
                  ),
                ),
                if (_orgType == 'CORPORATE') ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _deptsCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Departamentos iniciales (separados por coma)',
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: _descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Descripción / Propuesta de valor'),
                ),
                const SizedBox(height: 12),
                const Text('Licencia CarviGym Business', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('Starter · 79 €/mes'),
                      selected: _tier == 'STARTER',
                      onSelected: (_) => setState(() => _tier = 'STARTER'),
                    ),
                    ChoiceChip(
                      label: const Text('Pro · 249 €/mes'),
                      selected: _tier == 'PRO',
                      onSelected: (_) => setState(() => _tier = 'PRO'),
                    ),
                    ChoiceChip(
                      label: const Text('Enterprise · 599 €/mes'),
                      selected: _tier == 'ENTERPRISE',
                      onSelected: (_) => setState(() => _tier = 'ENTERPRISE'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Ciclo Anual (-17%)'),
                      selected: _billingCycle == 'ANNUAL',
                      onSelected: (_) => setState(() => _billingCycle = 'ANNUAL'),
                    ),
                    ChoiceChip(
                      label: const Text('Ciclo Mensual'),
                      selected: _billingCycle == 'MONTHLY',
                      onSelected: (_) => setState(() => _billingCycle = 'MONTHLY'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('Colores Marca Blanca (Primario / Secundario)',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                const SizedBox(height: 8),
                _ColorSwatchRow(
                  swatches: _swatches,
                  selectedHex: _brandColor,
                  onSelect: (hex) => setState(() => _brandColor = hex),
                ),
                const SizedBox(height: 8),
                _ColorSwatchRow(
                  swatches: _swatches,
                  selectedHex: _secondaryColor,
                  onSelect: (hex) => setState(() => _secondaryColor = hex),
                ),
                if (_submitError != null) ...[
                  const SizedBox(height: 10),
                  Text(_submitError!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
                ],
                const SizedBox(height: 16),
                GradientButton(
                  label: 'Crear y activar ahora',
                  icon: Icons.rocket_launch_rounded,
                  loading: _submitting,
                  onPressed: _submitting ? null : _submit,
                ),
              ],
            ),
          ),
        );
}

class _QuoteRequestSheet extends ConsumerStatefulWidget {
  final String initialTier;
  final String initialOrgType;
  final String initialBillingCycle;
  final int initialSeats;

  const _QuoteRequestSheet({
    required this.initialTier,
    required this.initialOrgType,
    required this.initialBillingCycle,
    required this.initialSeats,
  });

  @override
  ConsumerState<_QuoteRequestSheet> createState() => _QuoteRequestSheetState();
}

class _QuoteRequestSheetState extends ConsumerState<_QuoteRequestSheet> {
  final _companyCtrl = TextEditingController();
  final _contactCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  late final TextEditingController _seatsCtrl;
  final _locationsCtrl = TextEditingController(text: '1');
  final _notesCtrl = TextEditingController();

  late String _tier;
  late String _orgType;
  late String _billingCycle;
  bool _submitting = false;

  String? _companyError;
  String? _contactError;
  String? _emailError;
  String? _seatsError;
  String? _submitError;

  @override
  void initState() {
    super.initState();
    _tier = widget.initialTier;
    _orgType = widget.initialOrgType;
    _billingCycle = widget.initialBillingCycle;
    _seatsCtrl = TextEditingController(text: '${widget.initialSeats}');
  }

  @override
  void dispose() {
    _companyCtrl.dispose();
    _contactCtrl.dispose();
    _emailCtrl.dispose();
    _seatsCtrl.dispose();
    _locationsCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final company = _companyCtrl.text.trim();
    final contact = _contactCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final seats = int.tryParse(_seatsCtrl.text.trim());
    final locs = (int.tryParse(_locationsCtrl.text.trim()) ?? 1).clamp(1, 500);
    final validEmail = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);

    setState(() {
      _companyError = company.length < 2 ? 'Indica el nombre de tu empresa o club' : null;
      _contactError = contact.length < 2 ? 'Indica tu nombre de contacto' : null;
      _emailError = !validEmail ? 'Introduce un correo corporativo válido' : null;
      _seatsError = (seats == null || seats < 10 || seats > 50000) ? 'Entre 10 y 50.000 plazas' : null;
      _submitError = null;
    });
    if (_companyError != null || _contactError != null || _emailError != null || _seatsError != null) {
      return;
    }

    setState(() => _submitting = true);
    try {
      final quote = await ref.read(organizationRepositoryProvider).createQuote(
            orgType: _orgType,
            requestedTier: _tier,
            billingCycle: _billingCycle,
            estimatedSeats: seats!,
            locationsCount: locs,
            companyName: company,
            contactName: contact,
            contactEmail: email,
            notes: _notesCtrl.text.trim(),
          );
      if (!mounted) return;
      Navigator.of(context).pop(quote);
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
              const Text(
                'Solicitar Presupuesto Comercial',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
              ),
                const SizedBox(height: 4),
                const Text(
                  'Recibe una propuesta personalizada y activa una prueba guiada para tu equipo.',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final t in const ['STARTER', 'PRO', 'ENTERPRISE'])
                      ChoiceChip(
                        label: Text(SpanishLabels.subscriptionTierLabel(t)),
                        selected: _tier == t,
                        onSelected: (_) => setState(() => _tier = t),
                      ),
                    ChoiceChip(
                      label: Text(_billingCycle == 'ANNUAL' ? 'Anual (-17%)' : 'Mensual'),
                      selected: true,
                      onSelected: (_) => setState(
                        () => _billingCycle = _billingCycle == 'ANNUAL' ? 'MONTHLY' : 'ANNUAL',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _companyCtrl,
                  decoration: InputDecoration(
                    labelText: 'Empresa o Gimnasio',
                    errorText: _companyError,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _contactCtrl,
                        decoration: InputDecoration(
                          labelText: 'Tu nombre',
                          errorText: _contactError,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: InputDecoration(
                          labelText: 'Email profesional',
                          errorText: _emailError,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _seatsCtrl,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: 'Socios / Empleados est.',
                          errorText: _seatsError,
                        ),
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
                const SizedBox(height: 10),
                TextField(
                  controller: _notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Objetivos o comentarios (opcional)'),
                ),
                if (_submitError != null) ...[
                  const SizedBox(height: 10),
                  Text(_submitError!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
                ],
                const SizedBox(height: 14),
                GradientButton(
                  label: 'Enviar solicitud de presupuesto',
                  icon: Icons.send_rounded,
                  loading: _submitting,
                  onPressed: _submitting ? null : _submit,
                ),
              ],
            ),
          ),
        );
}

class _ColorSwatchRow extends StatelessWidget {
  final List<String> swatches;
  final String selectedHex;
  final ValueChanged<String> onSelect;

  const _ColorSwatchRow({
    required this.swatches,
    required this.selectedHex,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 10,
        runSpacing: 8,
        children: swatches.map((hex) {
          final color = parseHexColor(hex);
          final selected = selectedHex.toUpperCase() == hex.toUpperCase();
          return GestureDetector(
            onTap: () => onSelect(hex),
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? Colors.white : Colors.white.withValues(alpha: 0.15),
                  width: selected ? 2.5 : 1,
                ),
              ),
              child: selected ? Icon(Icons.check, size: 16, color: pickOnColor(color)) : null,
            ),
          );
        }).toList(),
      );
}

class _DepartmentChallengeStandingsSheet extends ConsumerStatefulWidget {
  final int orgId;
  final Challenge challenge;

  const _DepartmentChallengeStandingsSheet({
    required this.orgId,
    required this.challenge,
  });

  @override
  ConsumerState<_DepartmentChallengeStandingsSheet> createState() =>
      _DepartmentChallengeStandingsSheetState();
}

class _DepartmentChallengeStandingsSheetState
    extends ConsumerState<_DepartmentChallengeStandingsSheet> {
  late Future<List<DepartmentChallengeStanding>> _future;

  @override
  void initState() {
    super.initState();
    _future = ref
        .read(organizationRepositoryProvider)
        .getChallengeDepartmentLeaderboard(widget.orgId, widget.challenge.id);
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Clasificación por departamentos',
            style: AppTheme.label.copyWith(color: brand.secondary),
          ),
            const SizedBox(height: 2),
            Text(
              widget.challenge.title,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            FutureBuilder<List<DepartmentChallengeStanding>>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const ListCardsSkeleton(
                    count: 3,
                    height: 60,
                    padding: EdgeInsets.symmetric(vertical: 8),
                  );
                }
                if (snap.hasError) {
                  return ErrorState(
                    apiErrorMessage(snap.error!),
                    onRetry: () => setState(() {
                      _future = ref
                          .read(organizationRepositoryProvider)
                          .getChallengeDepartmentLeaderboard(widget.orgId, widget.challenge.id);
                    }),
                  );
                }
                final standings = snap.data ?? const [];
                if (standings.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'Aún no hay puntuaciones por departamento en este reto.',
                      style: TextStyle(color: AppTheme.textSecondary),
                    ),
                  );
                }
                return ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 340),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: standings.length,
                    itemBuilder: (_, i) {
                      final s = standings[i];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: s.position == 1
                                ? AppTheme.warning.withValues(alpha: 0.65)
                                : AppTheme.border,
                          ),
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 30,
                              child: Text(
                                '#${s.position}',
                                style: AppTheme.display(
                                  20,
                                  color: s.position <= 3 ? AppTheme.warning : AppTheme.textSecondary,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    s.department,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                  ),
                                  Text(
                                    '${s.participants} participantes · Total ${s.totalScore.toStringAsFixed(0)}',
                                    style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  s.averageScorePerParticipant.toStringAsFixed(1),
                                  style: AppTheme.display(18, color: brand.primary),
                                ),
                                const Text('media/pers.', style: TextStyle(fontSize: 10, color: AppTheme.textMuted)),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ],
        ),
      );
  }
}

const _kDefaultParqQuestions = <ParqQuestion>[
  ParqQuestion(
    id: 'q1',
    text: '¿Alguna vez un médico te ha dicho que tienes una afección cardíaca o presión arterial alta?',
  ),
  ParqQuestion(
    id: 'q2',
    text: '¿Sientes dolor en el pecho en reposo, durante tus actividades diarias o al hacer ejercicio?',
  ),
  ParqQuestion(
    id: 'q3',
    text: '¿Pierdes el equilibrio por mareos o has perdido el conocimiento en los últimos 12 meses?',
  ),
  ParqQuestion(
    id: 'q4',
    text: '¿Te han diagnosticado alguna otra enfermedad crónica aparte de una afección cardíaca o hipertensión?',
  ),
  ParqQuestion(
    id: 'q5',
    text: '¿Tomas actualmente medicamentos recetados para alguna afección médica crónica?',
  ),
  ParqQuestion(
    id: 'q6',
    text: '¿Tienes o has tenido en los últimos 12 meses un problema óseo, articular o de tejidos blandos que empeore con el ejercicio?',
  ),
  ParqQuestion(
    id: 'q7',
    text: '¿Alguna vez un médico te ha dicho que solo debes hacer actividad física bajo supervisión médica?',
  ),
];

class _DigitalWaiverSignSheet extends ConsumerStatefulWidget {
  final OrganizationSummary org;
  final WaiverTemplate waiver;

  const _DigitalWaiverSignSheet({
    required this.org,
    required this.waiver,
  });

  @override
  ConsumerState<_DigitalWaiverSignSheet> createState() => _DigitalWaiverSignSheetState();
}

class _DigitalWaiverSignSheetState extends ConsumerState<_DigitalWaiverSignSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _iceNameCtrl;
  late final TextEditingController _icePhoneCtrl;
  late final TextEditingController _iceRelationCtrl;
  late final List<ParqQuestion> _questions;
  late final Map<String, bool> _answers;

  bool _acceptedLegal = false;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final prev = widget.waiver.myAcceptance;
    _nameCtrl = TextEditingController(text: prev?.signedFullName ?? '');
    _iceNameCtrl = TextEditingController(text: prev?.emergencyContactName ?? '');
    _icePhoneCtrl = TextEditingController(text: prev?.emergencyContactPhone ?? '');
    _iceRelationCtrl = TextEditingController(text: prev?.emergencyContactRelation ?? '');
    _questions = widget.waiver.parqQuestions.isNotEmpty
        ? widget.waiver.parqQuestions
        : _kDefaultParqQuestions;
    _answers = {
      for (final q in _questions) q.id: false,
    };
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _iceNameCtrl.dispose();
    _icePhoneCtrl.dispose();
    _iceRelationCtrl.dispose();
    super.dispose();
  }

  bool get _hasAnyParqYes => _answers.values.any((v) => v);

  Future<void> _submit() async {
    final fullName = _nameCtrl.text.trim();
    final iceName = _iceNameCtrl.text.trim();
    final icePhone = _icePhoneCtrl.text.trim();
    final iceRelation = _iceRelationCtrl.text.trim();

    if (fullName.length < 2) {
      setState(() => _error = 'Introduce tu nombre completo para la firma digital.');
      return;
    }
    if (widget.waiver.requireEmergencyContact && (iceName.length < 2 || icePhone.length < 6)) {
      setState(
        () => _error = 'Indica un contacto de emergencia (ICE) y teléfono válido.',
      );
      return;
    }
    if (!_acceptedLegal) {
      setState(() => _error = 'Debes marcar la casilla de consentimiento antes de firmar.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final acceptance = await ref.read(organizationRepositoryProvider).acceptWaiver(
            widget.org.id,
            signedFullName: fullName,
            parqAnswers: widget.waiver.requireParq ? Map<String, bool>.from(_answers) : const {},
            emergencyContactName: iceName.isEmpty ? null : iceName,
            emergencyContactPhone: icePhone.isEmpty ? null : icePhone,
            emergencyContactRelation: iceRelation.isEmpty ? null : iceRelation,
          );
      if (!mounted) return;
      Navigator.of(context).pop(acceptance);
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
    final brand = BrandTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'WAIVER DIGITAL · v${widget.waiver.versionNumber}',
                        style: AppTheme.label.copyWith(color: brand.secondary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.waiver.title,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar waiver',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              constraints: const BoxConstraints(maxHeight: 160),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.border),
              ),
              child: SingleChildScrollView(
                child: Text(
                  widget.waiver.legalBody,
                  style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary, height: 1.45),
                ),
              ),
            ),
            if (widget.waiver.requireParq) ...[
              const SizedBox(height: 14),
              Text(
                'CUESTIONARIO DE SALUD PAR-Q+ (7 PREGUNTAS)',
                style: AppTheme.label.copyWith(color: brand.secondary),
              ),
              const SizedBox(height: 6),
              for (var i = 0; i < _questions.length; i++) ...[
                Builder(
                  builder: (_) {
                    final q = _questions[i];
                    final val = _answers[q.id] ?? false;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: val
                              ? AppTheme.warning.withValues(alpha: 0.65)
                              : AppTheme.border,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${i + 1}. ${q.text}',
                            style: const TextStyle(fontSize: 12.5, height: 1.35),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              ChoiceChip(
                                key: Key('parq_${q.id}_no'),
                                label: const Text('No'),
                                selected: !val,
                                onSelected: (_) => setState(() => _answers[q.id] = false),
                              ),
                              const SizedBox(width: 8),
                              ChoiceChip(
                                key: Key('parq_${q.id}_yes'),
                                label: const Text('Sí'),
                                selected: val,
                                selectedColor: AppTheme.warning,
                                onSelected: (_) => setState(() => _answers[q.id] = true),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
              if (_hasAnyParqYes)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.warning.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.warning.withValues(alpha: 0.55)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.medical_information_rounded, color: AppTheme.warning, size: 18),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Has marcado "Sí" en una o más preguntas PAR-Q+. El equipo del club revisará tu aptitud médica.',
                          style: TextStyle(fontSize: 11.5, color: AppTheme.textPrimary),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 8),
            Text(
              'CONTACTO DE EMERGENCIA (ICE)',
              style: AppTheme.label.copyWith(color: brand.secondary),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('waiver_ice_name_field'),
              controller: _iceNameCtrl,
              decoration: InputDecoration(
                labelText: widget.waiver.requireEmergencyContact
                    ? 'Nombre contacto de emergencia (ICE) *'
                    : 'Nombre contacto de emergencia (opcional)',
                hintText: 'Ej: María Gómez',
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('waiver_ice_phone_field'),
                    controller: _icePhoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: widget.waiver.requireEmergencyContact
                          ? 'Teléfono ICE *'
                          : 'Teléfono ICE',
                      hintText: '+34 600 123 456',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: const Key('waiver_ice_relation_field'),
                    controller: _iceRelationCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Relación',
                      hintText: 'Pareja / Familiar',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('waiver_signature_name_field'),
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Nombre completo (firma digital) *',
                hintText: 'Escribe tu nombre y apellidos',
                prefixIcon: Icon(Icons.draw_rounded, size: 18),
              ),
            ),
            const SizedBox(height: 8),
            Material(
              type: MaterialType.transparency,
              child: CheckboxListTile(
                key: const Key('waiver_consent_checkbox'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _acceptedLegal,
                onChanged: _submitting ? null : (v) => setState(() => _acceptedLegal = v ?? false),
                title: const Text(
                  'He leído y acepto las condiciones legales y declaro veraces mis respuestas PAR-Q+.',
                  style: TextStyle(fontSize: 12.5, height: 1.3),
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
            ],
            const SizedBox(height: 12),
            GradientButton(
              key: const Key('waiver_submit_button'),
              label: 'Firmar y aceptar Waiver',
              icon: Icons.verified_user_rounded,
              loading: _submitting,
              onPressed: _submitting ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }
}
