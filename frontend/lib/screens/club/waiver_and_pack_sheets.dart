part of 'b2b_dashboard_screen.dart';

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
