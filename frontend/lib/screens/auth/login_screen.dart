import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../features/anatomy3d/anatomy3d.dart';
import '../../providers/auth_provider.dart';
import '../../repositories/api_client.dart';
import '../../services/screen_security_service.dart';
import '../../widgets/common/server_settings.dart';
import '../../widgets/ui/aurora_background.dart';
import '../../widgets/ui/ui.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _obscure = true;
  bool _loading = false;
  bool _disposed = false;
  Future<void> Function()? _releaseScreenSecurity;

  @override
  void initState() {
    super.initState();
    _acquireScreenSecurity();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(authStateProvider.notifier).consumeSessionExpiredNotice()) {
        ScaffoldMessenger.of(context).showSnackBar(
          errorSnackBar('Tu sesión ha caducado'),
        );
      }
    });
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
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_loading) return;
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);
    await ref.read(authStateProvider.notifier).login(
          _usernameCtrl.text.trim(),
          _passwordCtrl.text,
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

  Widget _buildLoginForm(BrandTheme brand, {required bool disableAnimations}) {
    final logoBadge = Center(
      child: Container(
        width: 84,
        height: 84,
        decoration: BoxDecoration(
          gradient: brand.brandGradient,
          borderRadius: BorderRadius.circular(26),
          boxShadow: [
            BoxShadow(color: brand.primary.withValues(alpha: 0.48), blurRadius: 30),
          ],
        ),
        child: Icon(Icons.fitness_center_rounded, size: 44, color: brand.onBrandGradient),
      ),
    );

    final items = <Widget>[
      disableAnimations
          ? logoBadge
          : logoBadge.animate().scale(duration: 600.ms, curve: Curves.elasticOut),
      const SizedBox(height: 20),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text('CARVIGYM', textAlign: TextAlign.center, style: AppTheme.display(44)),
      ),
      const SizedBox(height: 4),
      const Text(
        'Bienvenido de nuevo. Tus rangos te esperan.',
        textAlign: TextAlign.center,
        style: TextStyle(color: AppTheme.textSecondary),
      ),
      const SizedBox(height: 32),
      TextFormField(
        controller: _usernameCtrl,
        autofillHints: const [AutofillHints.username],
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(
          hintText: 'Usuario o email',
          prefixIcon: Icon(Icons.person_outline_rounded),
        ),
        validator: (v) => v!.trim().isEmpty ? 'Campo obligatorio' : null,
      ),
      const SizedBox(height: 14),
      TextFormField(
        controller: _passwordCtrl,
        obscureText: _obscure,
        autofillHints: const [AutofillHints.password],
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          hintText: 'Contraseña',
          prefixIcon: const Icon(Icons.lock_outline_rounded),
          suffixIcon: IconButton(
            tooltip: _obscure ? 'Mostrar contraseña' : 'Ocultar contraseña',
            icon: Icon(_obscure ? Icons.visibility_rounded : Icons.visibility_off_rounded),
            onPressed: () => setState(() => _obscure = !_obscure),
          ),
        ),
        validator: (v) => v!.isEmpty ? 'Campo obligatorio' : null,
        onFieldSubmitted: (_) => _login(),
      ),
      const SizedBox(height: 26),
      GradientButton(
        label: 'Iniciar sesión',
        icon: Icons.login_rounded,
        loading: _loading,
        onPressed: _loading ? null : _login,
      ),
      const SizedBox(height: 12),
      TextButton(
        onPressed: _loading ? null : () => context.go('/register'),
        child: const Text('¿No tienes cuenta? Regístrate'),
      ),
      const SizedBox(height: 16),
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
              : items.animate(interval: 50.ms).fadeIn(duration: 350.ms).slideY(begin: 0.1),
        ),
      ),
    );
  }

  Widget _buildDesktopShowcase(BrandTheme brand) {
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
                      Icon(Icons.view_in_ar_rounded, size: 14, color: brand.secondary),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'CARVIGYM · MOTOR ANATÓMICO 3D',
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
                    'ENTRENA CON PRECISIÓN 3D',
                    style: AppTheme.display(48),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Mapa muscular interactivo, Spotter IA en tiempo real, mesociclos periodizados y duelos 3D con tu comunidad.',
                  style: TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 15,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 22),
                AnatomyViewer3D(
                  autoRotate: true,
                  interactive: false,
                  showControls: false,
                  initialXray: true,
                  height: 380,
                  accentColor: brand.secondary,
                  muscleColors: {
                    'CHEST': brand.primary,
                    'SHOULDERS': brand.secondary,
                    'QUADS': brand.primary,
                    'ABS': brand.secondary,
                    'LATS': brand.primary,
                  },
                  muscleIntensity: const {
                    'CHEST': 0.82,
                    'SHOULDERS': 0.72,
                    'QUADS': 0.78,
                    'ABS': 0.70,
                    'LATS': 0.76,
                  },
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _FeatureBadge(icon: Icons.threesixty_rounded, label: 'Anatomía 3D', color: brand.secondary),
                    _FeatureBadge(icon: Icons.auto_awesome_rounded, label: 'Mesociclos IA', color: brand.primary),
                    const _FeatureBadge(icon: Icons.sports_mma_rounded, label: 'Duelos y Boss Raid', color: AppTheme.hot),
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
    final isDesktop = MediaQuery.sizeOf(context).width >= 960;

    return Scaffold(
      body: AuroraBackground(
        child: SafeArea(
          child: isDesktop
              ? Row(
                  children: [
                    Expanded(flex: 6, child: _buildDesktopShowcase(brand)),
                    Expanded(
                      flex: 5,
                      child: Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(32),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 440),
                            child: AppCard(
                              variant: AppCardVariant.glass,
                              padding: const EdgeInsets.all(28),
                              margin: EdgeInsets.zero,
                              glow: brand.primary,
                              child: _buildLoginForm(brand, disableAnimations: disableAnimations),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(
                      MediaQuery.sizeOf(context).width < 400 ? 16 : 24,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: AppCard(
                        key: const Key('login_mobile_glass_card'),
                        variant: AppCardVariant.glass,
                        padding: EdgeInsets.all(
                          MediaQuery.sizeOf(context).width < 400 ? 20 : 26,
                        ),
                        margin: EdgeInsets.zero,
                        glow: brand.primary,
                        child: _buildLoginForm(
                          brand,
                          disableAnimations: disableAnimations,
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class _FeatureBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _FeatureBadge({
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
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
