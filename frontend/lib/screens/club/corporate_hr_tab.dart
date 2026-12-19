part of 'b2b_dashboard_screen.dart';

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
