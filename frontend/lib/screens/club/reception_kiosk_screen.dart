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
/// `EN SALA` check-in/check-out, and real-time `/topic/org/{orgId}` STOMP sync.
class ReceptionKioskScreen extends ConsumerStatefulWidget {
  final int orgId;
  const ReceptionKioskScreen({super.key, required this.orgId});

  @override
  ConsumerState<ReceptionKioskScreen> createState() => _ReceptionKioskScreenState();
}

class _ReceptionKioskScreenState extends ConsumerState<ReceptionKioskScreen> {
  final _passCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  final _passFocusNode = FocusNode();

  VoidCallback? _unsubOrgTopic;
  StreamSubscription<void>? _reconnectSub;
  StreamSubscription<WebSocketConnectionState>? _wsStateSub;

  WebSocketConnectionState _wsState = WebSocketConnectionState.disconnected;
  bool _submitting = false;
  bool _checkOutMode = false;
  String _searchQuery = '';
  String _rosterFilter = 'ALL'; // ALL | INSIDE
  CheckInResult? _lastResult;
  int? _liveOccupancyOverride;
  int? _liveOccupancyPctOverride;
  String? _lastLiveEventSummary;

  @override
  void initState() {
    super.initState();
    _initRealtime();
  }

  @override
  void didUpdateWidget(covariant ReceptionKioskScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orgId != widget.orgId) {
      _unsubOrgTopic?.call();
      _reconnectSub?.cancel();
      _wsStateSub?.cancel();
      _lastResult = null;
      _liveOccupancyOverride = null;
      _liveOccupancyPctOverride = null;
      _lastLiveEventSummary = null;
      _initRealtime();
    }
  }

  void _initRealtime() {
    final ws = ref.read(webSocketServiceProvider);
    _wsState = ws.state;
    _wsStateSub = ws.stateStream.listen((next) {
      if (!mounted) return;
      setState(() => _wsState = next);
    });
    _reconnectSub = ws.onReconnect.listen((_) {
      if (!mounted) return;
      _refreshAll();
    });
    _unsubOrgTopic = ws.subscribe('/topic/org/${widget.orgId}', (frame) {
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
          ref.invalidate(organizationDetailProvider(widget.orgId));
          ref.invalidate(b2bDashboardProvider(widget.orgId));
        }
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _unsubOrgTopic?.call();
    _reconnectSub?.cancel();
    _wsStateSub?.cancel();
    _passCtrl.dispose();
    _searchCtrl.dispose();
    _passFocusNode.dispose();
    super.dispose();
  }

  void _refreshAll({bool clearOverrides = false}) {
    if (clearOverrides && mounted) {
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
          : await repo.checkIn(
              widget.orgId,
              passCode: memberUserId == null ? effectiveCode : null,
              memberUserId: memberUserId,
              method: memberUserId == null ? 'KIOSK' : 'MANUAL',
            );
      if (!mounted) return;
      _passCtrl.clear();
      setState(() {
        _lastResult = res;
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

  @override
  Widget build(BuildContext context) {
    final detailAsync = ref.watch(organizationDetailProvider(widget.orgId));
    final b2bAsync = ref.watch(b2bDashboardProvider(widget.orgId));
    final org = detailAsync.valueOrNull?.organization;
    final scopedBrand = org != null ? brandThemeFromOrganization(org) : BrandTheme.of(context);
    final scopedTheme = AppTheme.buildDarkTheme(brand: scopedBrand);

    return Theme(
      data: scopedTheme,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Salir del quiosco',
            icon: const Icon(Icons.close_rounded),
            onPressed: () {
              if (Navigator.canPop(context)) {
                Navigator.pop(context);
              } else {
                GoRouter.maybeOf(context)?.go('/club');
              }
            },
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
        body: detailAsync.when(
          loading: () => const ClubSkeleton(),
          error: (e, _) => ErrorState(
            apiErrorMessage(e),
            onRetry: _refreshAll,
          ),
          data: (detail) {
            final organization = detail.organization;
            final occ = _liveOccupancyOverride ?? organization.currentOccupancy;
            final occPct = _liveOccupancyPctOverride ?? detail.occupancyPercent;
            final b2b = b2bAsync.valueOrNull;
            final isWide = MediaQuery.sizeOf(context).width >= 900;

            final leftColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildClubBanner(organization, detail, scopedBrand, occ, occPct),
                _buildScannerCard(scopedBrand),
                if (_lastResult != null) _buildAccessDecisionBanner(_lastResult!, scopedBrand),
              ],
            );

            final rightColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildLiveOccupancyCard(organization, detail, scopedBrand, occ, occPct),
                if (b2b != null) _buildLiveRosterPanel(b2b, scopedBrand),
              ],
            );

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
              child: ResponsiveContainer.dashboard(
                child: isWide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 6, child: leftColumn),
                          const SizedBox(width: 18),
                          Expanded(flex: 5, child: rightColumn),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          leftColumn,
                          rightColumn,
                        ],
                      ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildClubBanner(
    OrganizationSummary org,
    OrganizationDetail detail,
    BrandTheme brand,
    int occ,
    int occPct,
  ) =>
      AppCard(
        gradient: brand.heroGradient,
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
                      style: TextStyle(color: brand.secondary, fontSize: 11.5, fontWeight: FontWeight.w600),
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
    final isDenied = !res.accessGranted;
    final isOut = res.isCheckOut;
    final bannerColor = isDenied
        ? AppTheme.error
        : isOut
            ? AppTheme.accent
            : AppTheme.success;
    final onBanner = pickOnColor(bannerColor);
    final headline = isDenied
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
                  isDenied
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
    final activeInsideIds = b2b.recentCheckIns
        .where((c) => c.isActiveInside)
        .map((c) => c.userId)
        .toSet();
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
            for (final m in filtered.take(12)) ...[
              Builder(
                builder: (_) {
                  final isInside = activeInsideIds.contains(m.userId);
                  final insideEntry = activeCheckInsByUser[m.userId];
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
                                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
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
                                '${insideEntry != null ? ' · Desde ${DateFormat('HH:mm').format(insideEntry.checkedInAt)}' : ''}',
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
            ],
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
