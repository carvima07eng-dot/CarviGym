import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/app_prefs.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../repositories/api_client.dart';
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

  final _formKey = GlobalKey<FormState>();
  final _usernameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _displayNameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _loading = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;

  @override
  void dispose() {
    _usernameCtrl.dispose(); _emailCtrl.dispose();
    _displayNameCtrl.dispose(); _passwordCtrl.dispose(); _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    if (_loading || !_formKey.currentState!.validate()) return;
    setState(() => _loading = true);
    await ref.read(authStateProvider.notifier).register(
      _usernameCtrl.text.trim(), _emailCtrl.text.trim(),
      _passwordCtrl.text, _displayNameCtrl.text.trim(),
    );
    if (mounted) setState(() => _loading = false);
    final state = ref.read(authStateProvider);
    if (state.hasError && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(apiErrorMessage(state.error!)), backgroundColor: AppTheme.error),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: AuroraBackground(child: SafeArea(
      child: Center(child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: Form(
          key: _formKey,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Align(alignment: Alignment.centerLeft, child: IconButton(
              tooltip: 'Volver',
              onPressed: () => context.go(AppPrefs.introSeen ? '/login' : '/welcome'),
              icon: const Icon(Icons.arrow_back_rounded))),
            Text('Crea tu\ncuenta', style: AppTheme.display(48)),
            const SizedBox(height: 8),
            const Text('Tu progreso, tus rangos y tus récords, siempre contigo.',
              style: TextStyle(color: AppTheme.textSecondary)),
            const SizedBox(height: 28),
            TextFormField(
              controller: _displayNameCtrl, textCapitalization: TextCapitalization.words,
              maxLength: 50,
              decoration: const InputDecoration(hintText: 'Tu nombre', counterText: '',
                prefixIcon: Icon(Icons.badge_outlined)),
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
              maxLength: 20,
              decoration: const InputDecoration(hintText: 'Nombre de usuario', counterText: '',
                prefixIcon: Icon(Icons.alternate_email_rounded)),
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
              maxLength: 255,
              decoration: const InputDecoration(hintText: 'Email', counterText: '', prefixIcon: Icon(Icons.mail_outline_rounded)),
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
              controller: _passwordCtrl, obscureText: _obscurePassword,
              maxLength: 72,
              decoration: InputDecoration(
                hintText: 'Contraseña', counterText: '',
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
                if (s.length < 6) return 'Mínimo 6 caracteres';
                if (s.length > 72) return 'Máximo 72 caracteres';
                return null;
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _confirmCtrl, obscureText: _obscureConfirm,
              maxLength: 72,
              decoration: InputDecoration(
                hintText: 'Confirmar contraseña', counterText: '',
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
            const SizedBox(height: 28),
            GradientButton(label: 'Crear cuenta', icon: Icons.rocket_launch_rounded,
              loading: _loading, onPressed: _register),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => context.go('/login'),
              child: const Text('¿Ya tienes cuenta? Inicia sesión'),
            ),
            const SizedBox(height: 8),
            const Center(child: ServerIndicator()),
          ].animate(interval: 40.ms).fadeIn(duration: 300.ms).slideY(begin: 0.1)),
        )),
      )),
    )),
  );
}
