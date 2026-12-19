part of 'b2b_dashboard_screen.dart';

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
