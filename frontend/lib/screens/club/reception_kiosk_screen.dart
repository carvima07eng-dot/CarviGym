import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../config/spanish_labels.dart';
import '../../config/theme.dart';
import '../../models/organization.dart';
import '../../providers/organization_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/organization_repository.dart';
import '../../services/websocket_service.dart';
import '../../widgets/club/member_pass_sheet.dart';
import '../../widgets/ui/ui.dart';

/// Full-screen reception kiosk for HID/USB QR scanning, live member search,
/// scrollable `EN SALA` check-in/check-out, digital waiver red-flag override,
/// `WIN-XXXXX` win-back offer redemption, and staff-only `/topic/org/{orgId}/staff` STOMP sync.
class ReceptionKioskScreen extends ConsumerStatefulWidget {
  final int orgId;
  const ReceptionKioskScreen({super.key, required this.orgId});

  @override
  ConsumerState<ReceptionKioskScreen> createState() => _ReceptionKioskScreenState();
}

class _ReceptionKioskScreenState extends ConsumerState<ReceptionKioskScreen> {
  final _passCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  final _offerCtrl = TextEditingController();
  final _passFocusNode = FocusNode();

  VoidCallback? _unsubStaffTopic;
  StreamSubscription<void>? _reconnectSub;
  StreamSubscription<WebSocketConnectionState>? _wsStateSub;
  Timer? _stompDebounce;
  bool _staffTopicSubscribed = false;
  bool? _desiredStaffSub;
  bool _staffSubScheduled = false;

  WebSocketConnectionState _wsState = WebSocketConnectionState.disconnected;
  bool _submitting = false;
  bool _redeemingOffer = false;
  bool _checkOutMode = false;
  String _searchQuery = '';
  String _rosterFilter = 'ALL'; // ALL | INSIDE
  CheckInResult? _lastResult;
  String? _lastAttemptedPassCode;
  int? _lastAttemptedMemberUserId;
  RetentionIntervention? _lastRedeemedOffer;
  int? _liveOccupancyOverride;
  int? _liveOccupancyPctOverride;
  String? _lastLiveEventSummary;

  @override
  void initState() {
    super.initState();
    _initWsStateListener();
  }

  @override
  void didUpdateWidget(covariant ReceptionKioskScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orgId != widget.orgId) {
      _teardownRealtime();
      _lastResult = null;
      _lastAttemptedPassCode = null;
      _lastAttemptedMemberUserId = null;
      _lastRedeemedOffer = null;
      _liveOccupancyOverride = null;
      _liveOccupancyPctOverride = null;
      _lastLiveEventSummary = null;
      _initWsStateListener();
    }
  }

  void _initWsStateListener() {
    final ws = ref.read(webSocketServiceProvider);
    _wsState = ws.state;
    _wsStateSub?.cancel();
    _wsStateSub = ws.stateStream.listen((next) {
      if (!mounted) return;
      setState(() => _wsState = next);
    });
    _reconnectSub?.cancel();
    _reconnectSub = ws.onReconnect.listen((_) {
      if (!mounted || !_staffTopicSubscribed) return;
      _refreshAll();
    });
  }

  void _scheduleStaffSubscription(bool isAuthorizedStaff) {
    _desiredStaffSub = isAuthorizedStaff;
    if (_staffSubScheduled) return;
    _staffSubScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _staffSubScheduled = false;
      if (!mounted) return;
      final desired = _desiredStaffSub;
      if (desired != null) {
        _ensureStaffSubscription(desired);
      }
    });
  }

  void _ensureStaffSubscription(bool isAuthorizedStaff) {
    if (!isAuthorizedStaff) {
      if (_staffTopicSubscribed) {
        _unsubStaffTopic?.call();
        _unsubStaffTopic = null;
        _staffTopicSubscribed = false;
      }
      return;
    }
    if (_staffTopicSubscribed) return;
    _staffTopicSubscribed = true;
    final ws = ref.read(webSocketServiceProvider);
    _unsubStaffTopic = ws.subscribe('/topic/org/${widget.orgId}/staff', (frame) {
      if (!mounted || frame.body == null) return;
      try {
        final map = jsonDecode(frame.body!);
        if (map is Map) {
          final ev = OrgLiveEvent.fromJson(Map<String, dynamic>.from(map));
          setState(() {
            if (ev.liveOccupancy != null) _liveOccupancyOverride = ev.liveOccupancy;
            if (ev.occupancyPercent != null) _liveOccupancyPctOverride = ev.occupancyPercent;
            if (ev.summary.isNotEmpty) _lastLiveEventSummary = ev.summary;
          });
          _stompDebounce?.cancel();
          _stompDebounce = Timer(const Duration(milliseconds: 450), () {
            if (!mounted) return;
            ref.invalidate(organizationDetailProvider(widget.orgId));
            ref.invalidate(b2bDashboardProvider(widget.orgId));
          });
        }
      } catch (_) {}
    });
  }

  void _teardownRealtime() {
    _stompDebounce?.cancel();
    _stompDebounce = null;
    _unsubStaffTopic?.call();
    _unsubStaffTopic = null;
    _staffTopicSubscribed = false;
    _desiredStaffSub = null;
    _staffSubScheduled = false;
    _reconnectSub?.cancel();
    _reconnectSub = null;
    _wsStateSub?.cancel();
    _wsStateSub = null;
  }

  @override
  void dispose() {
    _teardownRealtime();
    _passCtrl.dispose();
    _searchCtrl.dispose();
    _offerCtrl.dispose();
    _passFocusNode.dispose();
    super.dispose();
  }

  void _refreshAll({bool clearOverrides = false}) {
    if (!mounted) return;
    if (clearOverrides) {
      setState(() {
        _liveOccupancyOverride = null;
        _liveOccupancyPctOverride = null;
      });
    }
    ref.invalidate(organizationDetailProvider(widget.orgId));
    ref.invalidate(b2bDashboardProvider(widget.orgId));
    ref.invalidate(wallboardProvider(widget.orgId));
    ref.invalidate(myOrganizationsProvider);
  }

  void _refocusScanner() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _passFocusNode.canRequestFocus) {
        _passFocusNode.requestFocus();
      }
    });
  }

  Future<void> _submit({
    required bool isCheckOut,
    String? passCode,
    int? memberUserId,
    bool overrideWaiver = false,
  }) async {
    final effectiveCode = passCode ?? _passCtrl.text.trim();
    if (memberUserId == null && effectiveCode.isEmpty) {
      showBrandedSnackBar(context, 'Escanea o introduce un código de pase QR');
      _refocusScanner();
      return;
    }
    if (_submitting) return;

    setState(() => _submitting = true);
    try {
      final repo = ref.read(organizationRepositoryProvider);
      final res = isCheckOut
          ? await repo.checkOut(
              widget.orgId,
              passCode: memberUserId == null ? effectiveCode : null,
              memberUserId: memberUserId,
              method: memberUserId == null ? 'KIOSK' : 'MANUAL',
            )
          : (overrideWaiver
              ? await repo.checkInWithWaiverOverride(
                  widget.orgId,
                  passCode: memberUserId == null ? effectiveCode : null,
                  memberUserId: memberUserId,
                  method: memberUserId == null ? 'KIOSK' : 'MANUAL',
                  overrideWaiver: true,
                )
              : await repo.checkIn(
                  widget.orgId,
                  passCode: memberUserId == null ? effectiveCode : null,
                  memberUserId: memberUserId,
                  method: memberUserId == null ? 'KIOSK' : 'MANUAL',
                ));
      if (!mounted) return;
      _passCtrl.clear();
      setState(() {
        _lastResult = res;
        _lastAttemptedPassCode = memberUserId == null ? effectiveCode : null;
        _lastAttemptedMemberUserId = memberUserId ?? (res.memberUserId > 0 ? res.memberUserId : null);
        _liveOccupancyOverride = res.currentOccupancy;
        _liveOccupancyPctOverride = res.occupancyPercent;
      });
      if (res.accessGranted) {
        AppTheme.celebrate();
      } else {
        AppTheme.impact();
      }
      _refreshAll();
    } catch (e) {
      if (!mounted) return;
      showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
        _refocusScanner();
      }
    }
  }

  Future<void> _confirmWaiverOverride(CheckInResult blocked) async {
    final confirmed = await showObsidianConfirmDialog(
      context: context,
      title: '¿Autorizar entrada sin Waiver?',
      message:
          'Se registrará un evento inmutable de auditoría autorizando el acceso puntual de ${blocked.memberName.isNotEmpty ? blocked.memberName : 'este socio'} pese a tener Waiver/PAR-Q+ pendiente.',
      confirmLabel: 'Confirmar override',
      cancelLabel: 'Cancelar',
      icon: Icons.gpp_maybe_rounded,
      accentColor: AppTheme.warning,
    );
    if (confirmed != true || !mounted) return;
    final hasPassCode =
        _lastAttemptedPassCode != null && _lastAttemptedPassCode!.trim().isNotEmpty;
    await _submit(
      isCheckOut: false,
      passCode: hasPassCode ? _lastAttemptedPassCode : null,
      memberUserId: hasPassCode ? null : _lastAttemptedMemberUserId,
      overrideWaiver: true,
    );
  }

  Future<void> _redeemWinBackOffer() async {
    final code = _offerCtrl.text.trim().toUpperCase();
    if (code.length < 4) {
      showBrandedSnackBar(context, 'Introduce un código de oferta válido (ej. WIN-ABC12)');
      return;
    }
    if (_redeemingOffer) return;
    setState(() => _redeemingOffer = true);
    try {
      final redeemed = await ref
          .read(organizationRepositoryProvider)
          .redeemRetentionOffer(widget.orgId, code);
      if (!mounted) return;
      _offerCtrl.clear();
      setState(() => _lastRedeemedOffer = redeemed);
      ref.invalidate(retentionSummaryProvider(widget.orgId));
      ref.invalidate(b2bDashboardProvider(widget.orgId));
      AppTheme.celebrate();
      showBrandedSnackBar(
        context,
        'Oferta ${redeemed.offerCode ?? code} canjeada para ${redeemed.memberName}',
        backgroundColor: AppTheme.success,
      );
    } catch (e) {
      if (!mounted) return;
      showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
    } finally {
      if (mounted) setState(() => _redeemingOffer = false);
    }
  }

  void _exitKiosk() {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      GoRouter.maybeOf(context)?.go('/club');
    }
  }

  @override
  Widget build(BuildContext context) {
    final detailAsync = ref.watch(organizationDetailProvider(widget.orgId));
    final org = detailAsync.valueOrNull?.organization;
    final isAuthorizedStaff = org != null && org.isKioskStaff;

    if (org != null) {
      _scheduleStaffSubscription(isAuthorizedStaff);
    }

    // Only watch staff-restricted B2B dashboard when viewer is confirmed staff.
    final b2bAsync = isAuthorizedStaff ? ref.watch(b2bDashboardProvider(widget.orgId)) : null;
    final scopedBrand = org != null ? brandThemeFromOrganization(org) : BrandTheme.of(context);
    final scopedTheme = AppTheme.buildDarkTheme(brand: scopedBrand);

    return Theme(
      data: scopedTheme,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Salir del quiosco',
            icon: const Icon(Icons.close_rounded),
            onPressed: _exitKiosk,
          ),
          title: const FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              'Quiosco de Recepción',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          actions: [
            if (isAuthorizedStaff)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: (_wsState == WebSocketConnectionState.connected
                              ? AppTheme.success
                              : AppTheme.textSecondary)
                          .withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: (_wsState == WebSocketConnectionState.connected
                                ? AppTheme.success
                                : AppTheme.border)
                            .withValues(alpha: 0.6),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.circle,
                          size: 8,
                          color: _wsState == WebSocketConnectionState.connected
                              ? AppTheme.success
                              : AppTheme.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _wsState == WebSocketConnectionState.connected ? 'En vivo' : 'Sinc.',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            IconButton(
              tooltip: 'Actualizar aforo',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () => _refreshAll(clearOverrides: true),
            ),
          ],
        ),
        body: HeroAtmosphere(
          primaryColor: scopedBrand.primary,
          secondaryColor: scopedBrand.secondary,
          child: detailAsync.when(
            loading: () => const ClubSkeleton(),
            error: (e, _) => ErrorState(
              apiErrorMessage(e),
              onRetry: _refreshAll,
            ),
            data: (detail) {
              final organization = detail.organization;
              if (!organization.isKioskStaff) {
                return _buildUnauthorizedGuard(organization, scopedBrand);
              }

              final occ = _liveOccupancyOverride ?? organization.currentOccupancy;
              final occPct = _liveOccupancyPctOverride ?? detail.occupancyPercent;
              final isWide = MediaQuery.sizeOf(context).width >= 900;

              final clubBanner = _buildClubBanner(organization, detail, scopedBrand, occ, occPct);
              final scannerCard = _buildScannerCard(scopedBrand);
              final decisionBanner = _lastResult != null
                  ? _buildAccessDecisionBanner(_lastResult!, scopedBrand)
                  : const SizedBox.shrink();
              final offerRedeemCard = _buildOfferRedeemCard(scopedBrand);
              final occupancyCard =
                  _buildLiveOccupancyCard(organization, detail, scopedBrand, occ, occPct);
              final rosterPanel = b2bAsync == null
                  ? const SizedBox.shrink()
                  : b2bAsync.when(
                      loading: () => const SizedBox.shrink(),
                      error: (e, _) => AppCard(
                        key: const Key('kiosk_roster_error_card'),
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            const Icon(Icons.cloud_off_rounded, color: AppTheme.warning, size: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'No se pudo cargar el listado de socios en sala: ${apiErrorMessage(e)}',
                                style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                              ),
                            ),
                            TextButton(
                              onPressed: () => ref.invalidate(b2bDashboardProvider(widget.orgId)),
                              child: const Text('Reintentar'),
                            ),
                          ],
                        ),
                      ),
                      data: (b2b) => _buildLiveRosterPanel(b2b, scopedBrand),
                    );

              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
                child: SizedBox(
                  width: double.infinity,
                  child: ResponsiveContainer.dashboard(
                    child: isWide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 6,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    clubBanner,
                                    scannerCard,
                                    decisionBanner,
                                    offerRedeemCard,
                                  ],
                                ),
                              ),
                              const SizedBox(width: 18),
                              Expanded(
                                flex: 5,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    occupancyCard,
                                    rosterPanel,
                                  ],
                                ),
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              clubBanner,
                              scannerCard,
                              decisionBanner,
                              occupancyCard,
                              rosterPanel,
                              offerRedeemCard,
                            ],
                          ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildUnauthorizedGuard(OrganizationSummary org, BrandTheme brand) => SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: SizedBox(
          width: double.infinity,
          child: ResponsiveContainer.narrow(
            child: AppCard(
              glow: AppTheme.error,
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: AppTheme.error.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                      border: Border.all(color: AppTheme.error.withValues(alpha: 0.55)),
                    ),
                    child: const Icon(Icons.lock_person_rounded, size: 28, color: AppTheme.error),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Acceso restringido al personal',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'El Quiosco de Recepción de ${org.name} solo está disponible para personal activo (Propietario, Administrador o Entrenador).',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppTheme.textSecondary,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 18),
                  GradientButton(
                    label: 'Volver a mi Club',
                    icon: Icons.arrow_back_rounded,
                    height: 46,
                    onPressed: _exitKiosk,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _buildClubBanner(
    OrganizationSummary org,
    OrganizationDetail detail,
    BrandTheme brand,
    int occ,
    int occPct,
  ) =>
      AppCard(
        variant: AppCardVariant.hero,
        glow: brand.primary,
        child: Row(
          children: [
            ClubLogoAvatar(
              logoUrl: org.logoUrl,
              orgType: org.orgType,
              size: 50,
              radius: 14,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    org.name.toUpperCase(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.display(28),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Aforo en vivo: $occ / ${org.maxCapacity} ($occPct%) · ${detail.checkInsToday} entradas hoy',
                    style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
                  ),
                  if (_lastLiveEventSummary != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Último evento: $_lastLiveEventSummary',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: brand.secondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );

  Widget _buildScannerCard(BrandTheme brand) => AppCard(
        glow: _checkOutMode ? brand.secondary : brand.primary,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Escáner USB / HID y Pase QR',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('Entrada'),
                      selected: !_checkOutMode,
                      onSelected: (_) => setState(() => _checkOutMode = false),
                    ),
                    ChoiceChip(
                      label: const Text('Salida'),
                      selected: _checkOutMode,
                      onSelected: (_) => setState(() => _checkOutMode = true),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passCtrl,
              focusNode: _passFocusNode,
              enabled: !_submitting,
              autofocus: true,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                hintText: 'CGPASS:... o código de pase (Enter para fichar)',
                prefixIcon: Icon(
                  Icons.qr_code_scanner_rounded,
                  color: _checkOutMode ? brand.secondary : brand.primary,
                ),
              ),
              onSubmitted: (_) => _submit(isCheckOut: _checkOutMode),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: GradientButton(
                    label: 'Registrar entrada',
                    icon: Icons.login_rounded,
                    loading: _submitting && !_checkOutMode,
                    height: 50,
                    onPressed: _submitting ? null : () => _submit(isCheckOut: false),
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: _submitting ? null : () => _submit(isCheckOut: true),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  ),
                  icon: const Icon(Icons.logout_rounded, size: 18),
                  label: const Text('Salida'),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _buildAccessDecisionBanner(CheckInResult res, BrandTheme brand) {
    final isWaiverBlocked = res.isWaiverBlocked && !res.accessGranted;
    final isDenied = !res.accessGranted;
    final isOut = res.isCheckOut;
    final bannerColor = isDenied
        ? AppTheme.error
        : isOut
            ? AppTheme.accent
            : AppTheme.success;
    final onBanner = pickOnColor(bannerColor);
    final headline = isWaiverBlocked
        ? 'WAIVER REQUERIDO'
        : isDenied
            ? 'ACCESO DENEGADO'
            : isOut
                ? 'SALIDA REGISTRADA'
                : res.alreadyCheckedIn
                    ? 'YA EN SALA'
                    : 'ACCESO CONCEDIDO';

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: AppTheme.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: bannerColor, width: 2.2),
        boxShadow: [
          BoxShadow(
            color: bannerColor.withValues(alpha: 0.3),
            blurRadius: 28,
            spreadRadius: -4,
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            color: bannerColor,
            child: Row(
              children: [
                Icon(
                  isWaiverBlocked
                      ? Icons.gpp_maybe_rounded
                      : isDenied
                          ? Icons.block_rounded
                          : isOut
                              ? Icons.logout_rounded
                              : Icons.verified_rounded,
                  size: 36,
                  color: onBanner,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          headline,
                          style: AppTheme.display(30, color: onBanner),
                        ),
                      ),
                      Text(
                        res.memberName.isNotEmpty ? res.memberName : 'Pase procesado',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: onBanner,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _KioskBadge(
                      label: SpanishLabels.membershipStatusLabel(res.membershipStatus),
                      color: SpanishLabels.membershipStatusColor(res.membershipStatus),
                    ),
                    if (res.planName.isNotEmpty)
                      _KioskBadge(label: res.planName, color: brand.primary),
                    _KioskBadge(
                      label: SpanishLabels.checkInMethodLabel(res.method),
                      color: brand.secondary,
                    ),
                    if (res.parqClearanceStatus != null &&
                        res.parqClearanceStatus!.trim().isNotEmpty)
                      _KioskBadge(
                        label: parqClearanceLabel(res.parqClearanceStatus),
                        color: parqClearanceColor(res.parqClearanceStatus),
                        icon: Icons.health_and_safety_rounded,
                      ),
                    if (res.currentStreak != null && res.currentStreak! > 0)
                      _KioskBadge(
                        label: '${res.currentStreak} días racha',
                        color: AppTheme.fire,
                        icon: Icons.local_fire_department_rounded,
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  res.message,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                if (isWaiverBlocked) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.error.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTheme.error),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.assignment_late_rounded, size: 18, color: AppTheme.error),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Exención digital / PAR-Q+ pendiente o requiere aptitud médica',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.error,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: _submitting ? null : () => _confirmWaiverOverride(res),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.warning,
                            side: const BorderSide(color: AppTheme.warning),
                          ),
                          icon: const Icon(Icons.admin_panel_settings_rounded, size: 17),
                          label: const Text('Autorizar entrada (Override auditado)'),
                        ),
                      ],
                    ),
                  ),
                ],
                if (res.capacityWarning) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.warning.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.warning),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.warning_amber_rounded, size: 18, color: AppTheme.warning),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Alerta de aforo elevado: ${res.currentOccupancy}/${res.maxCapacity} (${res.occupancyPercent}%)',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.warning,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (res.churnAlert != null && res.churnAlert!.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.fire.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.fire),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.radar_rounded, size: 18, color: AppTheme.fire),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            res.churnAlert!,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.warning,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOfferRedeemCard(BrandTheme brand) => AppCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.confirmation_number_rounded, size: 18, color: brand.secondary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Canjear oferta Win-Back (WIN-XXXXX)',
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _offerCtrl,
                    enabled: !_redeemingOffer,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      hintText: 'WIN-7X9KP',
                      prefixIcon: Icon(Icons.local_offer_rounded, size: 18),
                      isDense: true,
                    ),
                    onSubmitted: (_) => _redeemWinBackOffer(),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _redeemingOffer ? null : _redeemWinBackOffer,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: brand.secondary,
                    foregroundColor: pickOnColor(brand.secondary),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  ),
                  child: _redeemingOffer
                      ? const AppSpinner(size: 16, strokeWidth: 2)
                      : const Text('Canjear', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
            if (_lastRedeemedOffer != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.success.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.success),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle_rounded, size: 18, color: AppTheme.success),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${_lastRedeemedOffer!.offerCode ?? 'OFERTA'} canjeada · ${_lastRedeemedOffer!.memberName}'
                        '${_lastRedeemedOffer!.offerLabel != null ? ' (${_lastRedeemedOffer!.offerLabel})' : ''}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.success,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      );

  Widget _buildLiveOccupancyCard(
    OrganizationSummary org,
    OrganizationDetail detail,
    BrandTheme brand,
    int occ,
    int occPct,
  ) {
    final occColor = occPct >= 85
        ? AppTheme.error
        : occPct >= 60
            ? AppTheme.warning
            : AppTheme.success;

    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          ProgressRing(
            value: (occPct / 100.0).clamp(0.0, 1.0),
            size: 76,
            stroke: 8,
            gradient: LinearGradient(colors: [occColor, brand.secondary]),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('$occPct%', style: AppTheme.display(22, color: occColor)),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('AFORO EN SALA AHORA', style: AppTheme.label),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '$occ / ${org.maxCapacity} personas',
                    style: AppTheme.display(26, color: AppTheme.textPrimary),
                  ),
                ),
                Text(
                  '${detail.checkInsToday} entradas registradas hoy',
                  style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLiveRosterPanel(B2bDashboard b2b, BrandTheme brand) {
    final activeInsideIds = <int>{
      for (final c in b2b.recentCheckIns.where((c) => c.isActiveInside)) c.userId,
      for (final m in b2b.members.where((m) => m.currentlyInside)) m.userId,
    };
    final activeCheckInsByUser = <int, RecentCheckInItem>{
      for (final c in b2b.recentCheckIns.where((c) => c.isActiveInside)) c.userId: c,
    };

    final query = _searchQuery.trim().toLowerCase();
    final filtered = b2b.members.where((m) {
      if (_rosterFilter == 'INSIDE' && !activeInsideIds.contains(m.userId)) return false;
      if (query.isEmpty) return true;
      return m.displayName.toLowerCase().contains(query) ||
          m.username.toLowerCase().contains(query) ||
          m.passToken.toLowerCase().contains(query);
    }).toList();

    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Control Manual y Socios EN SALA',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              Wrap(
                spacing: 6,
                children: [
                  ChoiceChip(
                    label: Text('Todos (${b2b.members.length})'),
                    selected: _rosterFilter == 'ALL',
                    onSelected: (_) => setState(() => _rosterFilter = 'ALL'),
                  ),
                  ChoiceChip(
                    label: Text('EN SALA (${activeInsideIds.length})'),
                    selected: _rosterFilter == 'INSIDE',
                    onSelected: (_) => setState(() => _rosterFilter = 'INSIDE'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _searchCtrl,
            onChanged: (v) => setState(() => _searchQuery = v),
            decoration: InputDecoration(
              hintText: 'Buscar socio por nombre, @usuario o token...',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      tooltip: 'Limpiar búsqueda',
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _searchQuery = '');
                      },
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 10),
          if (filtered.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'No hay resultados para este filtro.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: ListView.builder(
                key: const Key('kiosk_live_roster_list'),
                shrinkWrap: true,
                itemCount: filtered.length,
                itemBuilder: (_, index) {
                  final m = filtered[index];
                  final isInside = activeInsideIds.contains(m.userId);
                  final since = m.checkedInSince ?? activeCheckInsByUser[m.userId]?.checkedInAt;
                  final statusColor = SpanishLabels.membershipStatusColor(m.membershipStatus);
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isInside ? AppTheme.success.withValues(alpha: 0.65) : AppTheme.border,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      m.displayName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                  ),
                                  if (isInside) ...[
                                    const SizedBox(width: 6),
                                    const _KioskBadge(label: 'EN SALA', color: AppTheme.success),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${SpanishLabels.membershipStatusLabel(m.membershipStatus)} · ${m.planName}'
                                '${since != null ? ' · Desde ${DateFormat('HH:mm').format(since)}' : ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11.5, color: statusColor),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (isInside)
                          OutlinedButton(
                            onPressed: _submitting
                                ? null
                                : () => _submit(isCheckOut: true, memberUserId: m.userId),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: brand.secondary,
                              side: BorderSide(color: brand.secondary.withValues(alpha: 0.5)),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            ),
                            child: const Text('Salida', style: TextStyle(fontSize: 12)),
                          )
                        else
                          ElevatedButton(
                            onPressed: _submitting
                                ? null
                                : () => _submit(isCheckOut: false, memberUserId: m.userId),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: brand.primary,
                              foregroundColor: brand.onPrimary,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                            child: const Text('Entrada', style: TextStyle(fontSize: 12)),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _KioskBadge extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;
  const _KioskBadge({required this.label, required this.color, this.icon});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.55)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 12, color: color),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color),
            ),
          ],
        ),
      );
}
