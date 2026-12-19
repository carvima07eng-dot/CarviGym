part of 'b2b_dashboard_screen.dart';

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
