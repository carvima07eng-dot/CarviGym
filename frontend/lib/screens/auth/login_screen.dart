import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../widgets/ui/aurora_background.dart';
import '../../widgets/ui/ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../repositories/api_client.dart';
import '../../widgets/common/server_settings.dart';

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

  @override
  void dispose() { _usernameCtrl.dispose(); _passwordCtrl.dispose(); super.dispose(); }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);
    await ref.read(authStateProvider.notifier).login(
      _usernameCtrl.text.trim(), _passwordCtrl.text,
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
            Center(child: Container(
              width: 84, height: 84,
              decoration: BoxDecoration(gradient: AppTheme.brandGradient,
                borderRadius: BorderRadius.circular(26),
                boxShadow: [BoxShadow(color: AppTheme.primary.withValues(alpha: 0.5), blurRadius: 30)]),
              child: const Icon(Icons.fitness_center_rounded, size: 44, color: Colors.white),
            ).animate().scale(duration: 600.ms, curve: Curves.elasticOut)),
            const SizedBox(height: 20),
            Text('CARVIGYM', textAlign: TextAlign.center, style: AppTheme.display(44)),
            const SizedBox(height: 4),
            const Text('Bienvenido de nuevo. Tus rangos te esperan.', textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textSecondary)),
            const SizedBox(height: 36),
            TextFormField(
              controller: _usernameCtrl,
              decoration: const InputDecoration(
                hintText: 'Usuario o email', prefixIcon: Icon(Icons.person_outline_rounded)),
              validator: (v) => v!.trim().isEmpty ? 'Campo obligatorio' : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _passwordCtrl, obscureText: _obscure,
              decoration: InputDecoration(
                hintText: 'Contraseña', prefixIcon: const Icon(Icons.lock_outline_rounded),
                suffixIcon: IconButton(
                  tooltip: _obscure ? 'Mostrar contraseña' : 'Ocultar contraseña',
                  icon: Icon(_obscure ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              validator: (v) => v!.isEmpty ? 'Campo obligatorio' : null,
              onFieldSubmitted: (_) => _login(),
            ),
            const SizedBox(height: 28),
            GradientButton(label: 'Iniciar sesión', icon: Icons.login_rounded,
              loading: _loading, onPressed: _login),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => context.go('/register'),
              child: const Text('¿No tienes cuenta? Regístrate'),
            ),
            const SizedBox(height: 16),
            const Center(child: ServerIndicator()),
          ].animate(interval: 50.ms).fadeIn(duration: 350.ms).slideY(begin: 0.1)),
        )),
      )),
    )),
  );
}
