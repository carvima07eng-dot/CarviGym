part of 'b2b_dashboard_screen.dart';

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
