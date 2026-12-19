part of 'b2b_dashboard_screen.dart';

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
