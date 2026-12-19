part of 'club_hub_screen.dart';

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
