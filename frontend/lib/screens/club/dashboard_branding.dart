part of 'b2b_dashboard_screen.dart';

class _SeatBar extends StatelessWidget {
  final String label;
  final int used;
  final int max;
  final Color color;
  const _SeatBar({required this.label, required this.used, required this.max, required this.color});

  @override
  Widget build(BuildContext context) {
    final pct = max <= 0 ? 0.0 : (used / max).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
            ),
            Text('$used / $max', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color)),
          ],
        ),
        const SizedBox(height: 4),
        AnimatedProgressBar(
          value: pct,
          height: 6,
          color: pct >= 0.9 ? AppTheme.error : color,
          trackColor: AppTheme.surface,
        ),
      ],
    );
  }
}

class _OpsTag extends StatelessWidget {
  final String label;
  final Color color;
  const _OpsTag({required this.label, required this.color});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color),
        ),
      );
}

// ------------------------------------------------------------------ WHITE-LABEL BRANDING STUDIO

class _WhiteLabelStudioCard extends ConsumerStatefulWidget {
  final OrganizationSummary org;
  final VoidCallback onSaved;
  final ValueChanged<PlanUpgradeInfo> onPlanUpgradeRequired;

  const _WhiteLabelStudioCard({
    required this.org,
    required this.onSaved,
    required this.onPlanUpgradeRequired,
  });

  @override
  ConsumerState<_WhiteLabelStudioCard> createState() => _WhiteLabelStudioCardState();
}

class _WhiteLabelStudioCardState extends ConsumerState<_WhiteLabelStudioCard> {
  late final TextEditingController _taglineCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _billingEmailCtrl;
  late final TextEditingController _deptsCtrl;
  late final TextEditingController _capCtrl;
  late final TextEditingController _feeCtrl;
  late final TextEditingController _lateCancelCtrl;
  late String _primaryHex;
  late String _secondaryHex;
  late bool _isPublicDirectory;
  late bool _requireApproval;
  late bool _allowSelfCheckIn;
  late bool _requireWaiverForAccess;
  bool _dirty = false;
  bool _saving = false;
  bool _uploadingLogo = false;
  String? _emailError;
  String? _capError;
  String? _feeError;
  String? _lateCancelError;
  String? _error;

  static const _swatches = ['#7C5CFF', '#00D9FF', '#22D39B', '#FF4D8D', '#FF8A00', '#FFC53D'];

  @override
  void initState() {
    super.initState();
    final o = widget.org;
    _taglineCtrl = TextEditingController(text: o.tagline ?? '');
    _descCtrl = TextEditingController(text: o.description ?? '');
    _billingEmailCtrl = TextEditingController(text: o.billingEmail ?? '');
    _deptsCtrl = TextEditingController(text: o.defaultDepartments ?? '');
    _capCtrl = TextEditingController(text: '${o.maxCapacity}');
    _feeCtrl = TextEditingController(text: o.monthlyFeeEur.toStringAsFixed(2));
    _lateCancelCtrl = TextEditingController(text: '${o.lateCancelHours}');
    _primaryHex = o.brandColor;
    _secondaryHex = o.secondaryColor;
    _isPublicDirectory = o.isPublicDirectory;
    _requireApproval = o.requireJoinApproval;
    _allowSelfCheckIn = o.allowSelfCheckIn;
    _requireWaiverForAccess = o.requireWaiverForAccess;
  }

  @override
  void didUpdateWidget(covariant _WhiteLabelStudioCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final switchedOrg = oldWidget.org.id != widget.org.id;
    final serverChanged = oldWidget.org.tagline != widget.org.tagline ||
        oldWidget.org.description != widget.org.description ||
        oldWidget.org.billingEmail != widget.org.billingEmail ||
        oldWidget.org.brandColor != widget.org.brandColor ||
        oldWidget.org.secondaryColor != widget.org.secondaryColor ||
        oldWidget.org.maxCapacity != widget.org.maxCapacity ||
        oldWidget.org.monthlyFeeEur != widget.org.monthlyFeeEur ||
        oldWidget.org.defaultDepartments != widget.org.defaultDepartments ||
        oldWidget.org.isPublicDirectory != widget.org.isPublicDirectory ||
        oldWidget.org.requireJoinApproval != widget.org.requireJoinApproval ||
        oldWidget.org.allowSelfCheckIn != widget.org.allowSelfCheckIn ||
        oldWidget.org.requireWaiverForAccess != widget.org.requireWaiverForAccess ||
        oldWidget.org.lateCancelHours != widget.org.lateCancelHours;
    if (switchedOrg || (serverChanged && !_dirty)) {
      final o = widget.org;
      _taglineCtrl.text = o.tagline ?? '';
      _descCtrl.text = o.description ?? '';
      _billingEmailCtrl.text = o.billingEmail ?? '';
      _deptsCtrl.text = o.defaultDepartments ?? '';
      _capCtrl.text = '${o.maxCapacity}';
      _feeCtrl.text = o.monthlyFeeEur.toStringAsFixed(2);
      _lateCancelCtrl.text = '${o.lateCancelHours}';
      _primaryHex = o.brandColor;
      _secondaryHex = o.secondaryColor;
      _isPublicDirectory = o.isPublicDirectory;
      _requireApproval = o.requireJoinApproval;
      _allowSelfCheckIn = o.allowSelfCheckIn;
      _requireWaiverForAccess = o.requireWaiverForAccess;
      _dirty = false;
      _emailError = null;
      _capError = null;
      _feeError = null;
      _lateCancelError = null;
      _error = null;
    }
  }

  @override
  void dispose() {
    _taglineCtrl.dispose();
    _descCtrl.dispose();
    _billingEmailCtrl.dispose();
    _deptsCtrl.dispose();
    _capCtrl.dispose();
    _feeCtrl.dispose();
    _lateCancelCtrl.dispose();
    super.dispose();
  }

  Future<void> _uploadLogo() async {
    if (_uploadingLogo) return;
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.gallery, maxWidth: 1024, imageQuality: 85);
      if (picked == null || !mounted) return;
      setState(() {
        _uploadingLogo = true;
        _error = null;
      });
      await ref.read(organizationRepositoryProvider).uploadLogo(widget.org.id, picked);
      if (!mounted) return;
      widget.onSaved();
      AppTheme.celebrate();
      showBrandedSnackBar(context, 'Logo corporativo actualizado', backgroundColor: AppTheme.success);
    } catch (e) {
      if (!mounted) return;
      final upgrade = parsePlanUpgradeError(e);
      if (upgrade != null) {
        widget.onPlanUpgradeRequired(upgrade);
      } else {
        setState(() => _error = apiErrorMessage(e));
      }
    } finally {
      if (mounted) setState(() => _uploadingLogo = false);
    }
  }

  static final _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  Future<void> _saveBrand() async {
    final email = _billingEmailCtrl.text.trim();
    final cap = int.tryParse(_capCtrl.text.trim());
    final fee = double.tryParse(_feeCtrl.text.trim().replaceAll(',', '.'));
    final lateCancel = int.tryParse(_lateCancelCtrl.text.trim());
    setState(() {
      _emailError = (email.isNotEmpty && !_emailRegex.hasMatch(email))
          ? 'Introduce un email de facturación válido'
          : null;
      _capError = (cap == null || cap < 5 || cap > 2000) ? 'Entre 5 y 2000' : null;
      _feeError = (fee == null || fee < 0 || fee > 5000) ? 'Entre 0 y 5000 €' : null;
      _lateCancelError = (lateCancel == null || lateCancel < 0 || lateCancel > 72)
          ? 'Entre 0 y 72 h'
          : null;
      _error = null;
    });
    if (_emailError != null || _capError != null || _feeError != null || _lateCancelError != null) {
      return;
    }
    setState(() => _saving = true);
    try {
      final depts = _deptsCtrl.text.trim();
      final hadDepts = (widget.org.defaultDepartments ?? '').trim().isNotEmpty;
      await ref.read(organizationRepositoryProvider).updateSubscription(
            widget.org.id,
            brandColor: _primaryHex,
            secondaryColor: _secondaryHex,
            tagline: _taglineCtrl.text.trim(),
            description: _descCtrl.text.trim(),
            billingEmail: email.isEmpty ? null : email,
            defaultDepartments: (depts.isNotEmpty || hadDepts) ? depts : null,
            maxCapacity: cap,
            monthlyFeeEur: fee,
            isPublicDirectory: _isPublicDirectory,
            requireJoinApproval: _requireApproval,
            allowSelfCheckIn: _allowSelfCheckIn,
            requireWaiverForAccess: _requireWaiverForAccess,
            lateCancelHours: lateCancel,
          );
      if (!mounted) return;
      _dirty = false;
      widget.onSaved();
      AppTheme.celebrate();
      showBrandedSnackBar(context, 'Identidad Marca Blanca guardada', backgroundColor: AppTheme.success);
    } catch (e) {
      if (!mounted) return;
      final upgrade = parsePlanUpgradeError(e);
      if (upgrade != null) {
        widget.onPlanUpgradeRequired(upgrade);
      } else {
        setState(() => _error = apiErrorMessage(e));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final previewBrand = BrandTheme.fromColors(
      primary: parseHexColor(_primaryHex),
      secondary: parseHexColor(_secondaryHex),
      isWhiteLabeled: true,
      clubName: widget.org.name,
      clubTagline: _taglineCtrl.text.trim(),
    );

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Live Brand Preview (scoped Theme so fallback ClubLogoAvatar reflects new swatches live)
          Theme(
            data: AppTheme.buildDarkTheme(brand: previewBrand),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: previewBrand.brandGradient,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  ClubLogoAvatar(
                    logoUrl: widget.org.logoUrl,
                    orgType: widget.org.orgType,
                    accentColor: previewBrand.onBrandGradient == AppTheme.background
                        ? AppTheme.background
                        : Colors.white.withValues(alpha: 0.2),
                    size: 46,
                    radius: 12,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.org.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.display(22, color: previewBrand.onBrandGradient),
                        ),
                        Text(
                          _taglineCtrl.text.trim().isNotEmpty
                              ? _taglineCtrl.text.trim()
                              : 'Vista previa en vivo de tu marca',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: previewBrand.onBrandGradient.withValues(alpha: 0.85),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Upload Logo Row
          OutlinedButton.icon(
            onPressed: _uploadingLogo ? null : _uploadLogo,
            icon: _uploadingLogo
                ? const AppSpinner(size: 16, strokeWidth: 2)
                : const Icon(Icons.upload_file_rounded, size: 18),
            label: Text(_uploadingLogo ? 'Subiendo logo...' : 'Subir logo del club (PNG/JPG)'),
          ),
          const SizedBox(height: 12),

          const Text('Color primario de marca', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          const SizedBox(height: 8),
          _buildSwatches(_primaryHex, (hex) => setState(() {
            _primaryHex = hex;
            _dirty = true;
          })),
          const SizedBox(height: 12),
          const Text('Color secundario / acento', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          const SizedBox(height: 8),
          _buildSwatches(_secondaryHex, (hex) => setState(() {
            _secondaryHex = hex;
            _dirty = true;
          })),
          const SizedBox(height: 12),

          TextField(
            controller: _taglineCtrl,
            onChanged: (_) => setState(() => _dirty = true),
            decoration: const InputDecoration(
              labelText: 'Eslogan / Tagline',
              hintText: 'Ej: Fuerza real con IA en cada serie',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _descCtrl,
            maxLines: 2,
            onChanged: (_) => _dirty = true,
            decoration: const InputDecoration(labelText: 'Descripción pública'),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('wl_billing_email_field'),
            controller: _billingEmailCtrl,
            keyboardType: TextInputType.emailAddress,
            onChanged: (_) {
              _dirty = true;
              if (_emailError != null) setState(() => _emailError = null);
            },
            decoration: InputDecoration(
              labelText: 'Email de facturación',
              hintText: 'facturacion@tuclub.com',
              errorText: _emailError,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('wl_default_depts_field'),
            controller: _deptsCtrl,
            onChanged: (_) => _dirty = true,
            decoration: const InputDecoration(
              labelText: 'Departamentos / Áreas por defecto (separados por coma)',
              hintText: 'Ingeniería, Producto, Ventas, RRHH',
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _capCtrl,
                  keyboardType: TextInputType.number,
                  onChanged: (_) {
                    _dirty = true;
                    if (_capError != null) setState(() => _capError = null);
                  },
                  decoration: InputDecoration(labelText: 'Aforo máx.', errorText: _capError),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _feeCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) {
                    _dirty = true;
                    if (_feeError != null) setState(() => _feeError = null);
                  },
                  decoration: InputDecoration(labelText: 'Cuota base €/mes', errorText: _feeError),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: const Key('wl_late_cancel_field'),
                  controller: _lateCancelCtrl,
                  keyboardType: TextInputType.number,
                  onChanged: (_) {
                    _dirty = true;
                    if (_lateCancelError != null) setState(() => _lateCancelError = null);
                  },
                  decoration: InputDecoration(
                    labelText: 'Cancel. (h)',
                    errorText: _lateCancelError,
                  ),
                ),
              ),
            ],
          ),
          Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                SwitchListTile(
                  key: const Key('wl_public_directory_switch'),
                  contentPadding: EdgeInsets.zero,
                  value: _isPublicDirectory,
                  onChanged: (v) => setState(() {
                    _isPublicDirectory = v;
                    _dirty = true;
                  }),
                  title: const Text('Visible en el directorio público', style: TextStyle(fontSize: 13)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _requireApproval,
                  onChanged: (v) => setState(() {
                    _requireApproval = v;
                    _dirty = true;
                  }),
                  title: const Text('Aprobar manualmente nuevos miembros', style: TextStyle(fontSize: 13)),
                ),
                SwitchListTile(
                  key: const Key('wl_allow_self_checkin_switch'),
                  contentPadding: EdgeInsets.zero,
                  value: _allowSelfCheckIn,
                  onChanged: (v) => setState(() {
                    _allowSelfCheckIn = v;
                    _dirty = true;
                  }),
                  title: const Text('Permitir auto check-in desde la app', style: TextStyle(fontSize: 13)),
                ),
                SwitchListTile(
                  key: const Key('wl_require_waiver_switch'),
                  contentPadding: EdgeInsets.zero,
                  value: _requireWaiverForAccess,
                  onChanged: (v) => setState(() {
                    _requireWaiverForAccess = v;
                    _dirty = true;
                  }),
                  title: const Text('Exigir Waiver & PAR-Q+ para entrar', style: TextStyle(fontSize: 13)),
                ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 6),
            Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
          ],
          const SizedBox(height: 10),
          GradientButton(
            key: const Key('wl_save_btn'),
            label: 'Guardar identidad Marca Blanca',
            icon: Icons.palette_rounded,
            loading: _saving,
            onPressed: _saving ? null : _saveBrand,
          ),
        ],
      ),
    );
  }

  Widget _buildSwatches(String selectedHex, ValueChanged<String> onSelect) => Wrap(
        spacing: 10,
        runSpacing: 8,
        children: _swatches.map((hex) {
          final color = parseHexColor(hex);
          final selected = selectedHex.toUpperCase() == hex.toUpperCase();
          return GestureDetector(
            onTap: () => onSelect(hex),
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? Colors.white : Colors.white.withValues(alpha: 0.15),
                  width: selected ? 2.5 : 1,
                ),
              ),
              child: selected ? Icon(Icons.check, color: pickOnColor(color), size: 17) : null,
            ),
          );
        }).toList(),
      );
}
