import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/app_prefs.dart';
import '../../config/theme.dart';
import '../../features/anatomy3d/anatomy3d.dart';
import '../../providers/auth_provider.dart';
import '../../repositories/api_client.dart';
import '../../services/screen_security_service.dart';
import '../../widgets/common/server_settings.dart';
import '../../widgets/ui/aurora_background.dart';
import '../../widgets/ui/ui.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});
  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  static final _usernamePattern = RegExp(r'^[a-zA-Z0-9._-]+$');
  static final _hasLetter = RegExp(r'\p{L}', unicode: true);
  static final _hasDigit = RegExp(r'\d');

  final _formKey = GlobalKey<FormState>();
  final _usernameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _displayNameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _loading = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _disposed = false;
  Future<void> Function()? _releaseScreenSecurity;

  @override
  void initState() {
    super.initState();
    _acquireScreenSecurity();
  }

  Future<void> _acquireScreenSecurity() async {
    final disposer = await ref.read(screenSecurityServiceProvider).acquire();
    if (_disposed) {
      await disposer();
    } else {
      _releaseScreenSecurity = disposer;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final release = _releaseScreenSecurity;
    _releaseScreenSecurity = null;
    if (release != null) {
      release();
    }
    _usernameCtrl.dispose();
    _emailCtrl.dispose();
    _displayNameCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    if (_loading || !_formKey.currentState!.validate()) return;
    setState(() => _loading = true);
    await ref.read(authStateProvider.notifier).register(
          _usernameCtrl.text.trim(),
          _emailCtrl.text.trim(),
          _passwordCtrl.text,
          _displayNameCtrl.text.trim(),
        );
    if (!mounted) return;
    setState(() => _loading = false);
    final state = ref.read(authStateProvider);
    if (state.hasError) {
      ScaffoldMessenger.of(context).showSnackBar(
        errorSnackBar(apiErrorMessage(state.error!)),
      );
    }
  }

  Widget _buildRegisterForm(
    BrandTheme brand, {
    required bool disableAnimations,
    required bool isDesktop,
  }) {
    final items = <Widget>[
      if (!isDesktop)
        Align(
          alignment: Alignment.centerLeft,
          child: IconButton(
            tooltip: 'Volver',
            onPressed: _loading
                ? null
                : () => context.go(AppPrefs.introSeen ? '/login' : '/welcome'),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
      if (isDesktop)
        Row(
          children: [
            IconButton(
              tooltip: 'Volver',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              onPressed: _loading
                  ? null
                  : () => context.go(AppPrefs.introSeen ? '/login' : '/welcome'),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            const SizedBox(width: 8),
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                gradient: brand.brandGradient,
                borderRadius: BorderRadius.circular(11),
                boxShadow: [
                  BoxShadow(
                    color: brand.primary.withValues(alpha: 0.4),
                    blurRadius: 14,
                  ),
                ],
              ),
              child: Icon(
                Icons.fitness_center_rounded,
                size: 20,
                color: brand.onBrandGradient,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'CARVIGYM',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.display(22).copyWith(letterSpacing: 1.0),
              ),
            ),
          ],
        ),
      if (isDesktop) const SizedBox(height: 14),
      Text('Crea tu\ncuenta', style: AppTheme.display(isDesktop ? 40 : 44)),
      const SizedBox(height: 8),
      const Text(
        'Tu progreso, tus rangos y tus récords, siempre contigo.',
        style: TextStyle(color: AppTheme.textSecondary),
      ),
      SizedBox(height: isDesktop ? 22 : 26),
      TextFormField(
        controller: _displayNameCtrl,
        textCapitalization: TextCapitalization.words,
        autofillHints: const [AutofillHints.name],
        textInputAction: TextInputAction.next,
        maxLength: 50,
        decoration: const InputDecoration(
          hintText: 'Tu nombre',
          counterText: '',
          prefixIcon: Icon(Icons.badge_outlined),
        ),
        validator: (v) {
          final t = v!.trim();
          if (t.isEmpty) return 'Dinos cómo te llamas';
          if (t.length > 50) return 'Máximo 50 caracteres';
          return null;
        },
      ),
      const SizedBox(height: 14),
      TextFormField(
        controller: _usernameCtrl,
        autofillHints: const [AutofillHints.newUsername],
        textInputAction: TextInputAction.next,
        maxLength: 20,
        decoration: const InputDecoration(
          hintText: 'Nombre de usuario',
          counterText: '',
          prefixIcon: Icon(Icons.alternate_email_rounded),
        ),
        validator: (v) {
          final t = v!.trim();
          if (t.length < 3) return 'Mínimo 3 caracteres';
          if (t.length > 20) return 'Máximo 20 caracteres';
          if (!_usernamePattern.hasMatch(t)) {
            return 'El usuario solo puede contener letras, números, punto, guion y guion bajo';
          }
          return null;
        },
      ),
      const SizedBox(height: 14),
      TextFormField(
        controller: _emailCtrl,
        autofillHints: const [AutofillHints.email],
        textInputAction: TextInputAction.next,
        maxLength: 255,
        decoration: const InputDecoration(
          hintText: 'Email',
          counterText: '',
          prefixIcon: Icon(Icons.mail_outline_rounded),
        ),
        keyboardType: TextInputType.emailAddress,
        validator: (v) {
          final t = v!.trim();
          if (t.length > 255) return 'Máximo 255 caracteres';
          if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)) {
            return 'Email no válido';
          }
          return null;
        },
      ),
      const SizedBox(height: 14),
      TextFormField(
        controller: _passwordCtrl,
        obscureText: _obscurePassword,
        autofillHints: const [AutofillHints.newPassword],
        textInputAction: TextInputAction.next,
        maxLength: 72,
        decoration: InputDecoration(
          hintText: 'Contraseña',
          helperText: 'Mín. 8 caracteres · al menos 1 letra y 1 número',
          helperMaxLines: 2,
          errorMaxLines: 2,
          counterText: '',
          prefixIcon: const Icon(Icons.lock_outline_rounded),
          suffixIcon: IconButton(
            tooltip: _obscurePassword ? 'Mostrar contraseña' : 'Ocultar contraseña',
            icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
            onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
          ),
        ),
        validator: (v) {
          final s = v ?? '';
          if (s.trim().isEmpty) return 'La contraseña es obligatoria';
          if (s.length > 72 || utf8.encode(s).length > 72) return 'Máximo 72 caracteres';
          if (s.length < 8) return 'Mínimo 8 caracteres';
          if (!_hasLetter.hasMatch(s) || !_hasDigit.hasMatch(s)) {
            return 'Debe incluir al menos una letra y un número';
          }
          return null;
        },
      ),
      const SizedBox(height: 14),
      TextFormField(
        controller: _confirmCtrl,
        obscureText: _obscureConfirm,
        autofillHints: const [AutofillHints.newPassword],
        textInputAction: TextInputAction.done,
        maxLength: 72,
        decoration: InputDecoration(
          hintText: 'Confirmar contraseña',
          counterText: '',
          prefixIcon: const Icon(Icons.lock_reset_rounded),
          suffixIcon: IconButton(
            tooltip: _obscureConfirm ? 'Mostrar contraseña' : 'Ocultar contraseña',
            icon: Icon(_obscureConfirm ? Icons.visibility_outlined : Icons.visibility_off_outlined),
            onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
          ),
        ),
        validator: (v) => v != _passwordCtrl.text ? 'Las contraseñas no coinciden' : null,
        onFieldSubmitted: (_) => _register(),
      ),
      const SizedBox(height: 24),
      GradientButton(
        label: 'Crear cuenta',
        icon: Icons.rocket_launch_rounded,
        loading: _loading,
        onPressed: _loading ? null : _register,
      ),
      const SizedBox(height: 12),
      TextButton(
        onPressed: _loading ? null : () => context.go('/login'),
        child: const Text('¿Ya tienes cuenta? Inicia sesión'),
      ),
      const SizedBox(height: 8),
      const Center(child: ServerIndicator()),
    ];

    return Form(
      key: _formKey,
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: disableAnimations
              ? items
              : items.animate(interval: 40.ms).fadeIn(duration: 300.ms).slideY(begin: 0.1),
        ),
      ),
    );
  }

  Widget _buildDesktopShowcase(
    BrandTheme brand, {
    required bool disableAnimations,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 28),
      child: Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: brand.secondary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: brand.secondary.withValues(alpha: 0.45)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.auto_awesome_rounded, size: 14, color: brand.secondary),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'CARVIGYM · ALTO RENDIMIENTO',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                            color: brand.secondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'FORJA TU MEJOR VERSIÓN',
                    style: AppTheme.display(48),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Desbloquea tu avatar muscular 3D, Coach IA personalizado, mesociclos periodizados y liga competitiva con tu comunidad.',
                  style: TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 15,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 22),
                AnatomyViewer3D(
                  autoRotate: !disableAnimations,
                  interactive: false,
                  showControls: false,
                  initialXray: true,
                  height: 360,
                  accentColor: brand.secondary,
                  muscleColors: {
                    'CHEST': brand.primary,
                    'SHOULDERS': brand.secondary,
                    'QUADS': brand.primary,
                    'ABS': brand.secondary,
                    'LATS': brand.primary,
                  },
                  muscleIntensity: const {
                    'CHEST': 0.84,
                    'SHOULDERS': 0.74,
                    'QUADS': 0.80,
                    'ABS': 0.72,
                    'LATS': 0.78,
                  },
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _RegisterFeaturePill(
                      icon: Icons.threesixty_rounded,
                      label: 'Anatomía 3D',
                      color: brand.secondary,
                    ),
                    _RegisterFeaturePill(
                      icon: Icons.auto_awesome_rounded,
                      label: 'Coach & Mesociclos IA',
                      color: brand.primary,
                    ),
                    const _RegisterFeaturePill(
                      icon: Icons.military_tech_rounded,
                      label: 'Rangos & Liga Semanal',
                      color: AppTheme.warning,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final isDesktop = MediaQuery.sizeOf(context).width >= 900;

    return Scaffold(
      body: AuroraBackground(
        child: SafeArea(
          child: isDesktop
              ? Row(
                  children: [
                    Expanded(
                      flex: 6,
                      child: _buildDesktopShowcase(
                        brand,
                        disableAnimations: disableAnimations,
                      ),
                    ),
                    Expanded(
                      flex: 5,
                      child: Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(32),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 440),
                            child: AppCard(
                              key: const Key('register_desktop_glass_card'),
                              variant: AppCardVariant.glass,
                              padding: const EdgeInsets.all(28),
                              margin: EdgeInsets.zero,
                              glow: brand.primary,
                              child: _buildRegisterForm(
                                brand,
                                disableAnimations: disableAnimations,
                                isDesktop: true,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: _buildRegisterForm(
                        brand,
                        disableAnimations: disableAnimations,
                        isDesktop: false,
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class _RegisterFeaturePill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _RegisterFeaturePill({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: AppTheme.card.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
