import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../config/app_prefs.dart';
import '../../widgets/ui/aurora_background.dart';
import '../../widgets/ui/ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../repositories/api_client.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});
  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _displayNameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _loading = false;

  @override
  void dispose() {
    _usernameCtrl.dispose(); _emailCtrl.dispose();
    _displayNameCtrl.dispose(); _passwordCtrl.dispose(); _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    if (!_formKey.currentState!.validate()) return;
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
              onPressed: () => context.go(AppPrefs.introSeen ? '/login' : '/welcome'),
              icon: const Icon(Icons.arrow_back_rounded))),
            Text('Crea tu\ncuenta', style: AppTheme.display(48)),
            const SizedBox(height: 8),
            const Text('Tu progreso, tus rangos y tus récords, siempre contigo.',
              style: TextStyle(color: AppTheme.textSecondary)),
            const SizedBox(height: 28),
            TextFormField(
              controller: _displayNameCtrl, textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(hintText: 'Tu nombre', prefixIcon: Icon(Icons.badge_outlined)),
              validator: (v) => v!.trim().isEmpty ? 'Dinos cómo te llamas' : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _usernameCtrl,
              decoration: const InputDecoration(hintText: 'Nombre de usuario',
                prefixIcon: Icon(Icons.alternate_email_rounded)),
              validator: (v) => v!.trim().length < 3 ? 'Mínimo 3 caracteres' : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _emailCtrl,
              decoration: const InputDecoration(hintText: 'Email', prefixIcon: Icon(Icons.mail_outline_rounded)),
              keyboardType: TextInputType.emailAddress,
              validator: (v) => !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v!.trim())
                ? 'Email no válido' : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _passwordCtrl, obscureText: true,
              decoration: const InputDecoration(hintText: 'Contraseña', prefixIcon: Icon(Icons.lock_outline_rounded)),
              validator: (v) => v!.length < 6 ? 'Mínimo 6 caracteres' : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _confirmCtrl, obscureText: true,
              decoration: const InputDecoration(hintText: 'Confirmar contraseña',
                prefixIcon: Icon(Icons.lock_reset_rounded)),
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
          ].animate(interval: 40.ms).fadeIn(duration: 300.ms).slideY(begin: 0.1)),
        )),
      )),
    )),
  );
}
