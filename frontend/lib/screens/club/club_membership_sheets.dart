part of 'club_hub_screen.dart';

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
