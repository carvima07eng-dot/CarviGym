import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../config/api_config.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/local_server.dart';
import '../../services/server_discovery.dart';

/// Tappable "Servidor: host" line that opens the server settings dialog.
class ServerIndicator extends StatefulWidget {
  const ServerIndicator({super.key});

  @override
  State<ServerIndicator> createState() => _ServerIndicatorState();
}

class _ServerIndicatorState extends State<ServerIndicator> {
  @override
  Widget build(BuildContext context) => TextButton.icon(
        onPressed: () async {
          await showServerSettingsDialog(context);
          if (mounted) setState(() {});
        },
        icon: const Icon(Icons.dns_outlined,
            size: 16, color: AppTheme.textSecondary),
        label: Text('Servidor: ${ApiConfig.host}',
            style:
                const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
      );
}

Future<void> showServerSettingsDialog(BuildContext context) => showDialog<void>(
    context: context, builder: (_) => const _ServerSettingsDialog());

class _ServerSettingsDialog extends ConsumerStatefulWidget {
  const _ServerSettingsDialog();

  @override
  ConsumerState<_ServerSettingsDialog> createState() =>
      _ServerSettingsDialogState();
}

class _ServerSettingsDialogState extends ConsumerState<_ServerSettingsDialog> {
  late final TextEditingController _ctrl =
      TextEditingController(text: ApiConfig.host);
  String? _status;
  bool? _ok;
  bool _testing = false;
  bool _saving = false;
  bool _confirming = false;
  bool _isCleartextRemoteInput = false;
  List<String> _lanIps = const [];

  @override
  void initState() {
    super.initState();
    _isCleartextRemoteInput = ApiConfig.isCleartextRemoteHost(_ctrl.text);
    _ctrl.addListener(_onHostTextChanged);
    if (LocalServer.isSupported) {
      LocalServer.lanAddresses().then((ips) {
        if (mounted) setState(() => _lanIps = ips);
      });
    }
  }

  void _onHostTextChanged() {
    final next = ApiConfig.isCleartextRemoteHost(_ctrl.text);
    if (next != _isCleartextRemoteInput && mounted) {
      setState(() => _isCleartextRemoteInput = next);
    }
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onHostTextChanged);
    _ctrl.dispose();
    super.dispose();
  }

  Future<bool> _confirmCleartextRemote(String normalizedHost) async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.card,
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppTheme.warning),
            SizedBox(width: 10),
            Expanded(child: Text('Conexión sin cifrar (HTTP)')),
          ],
        ),
        content: Text(
          'Estás a punto de conectar a un servidor público ($normalizedHost) '
          'usando HTTP sin cifrar.\n\n'
          'Tus credenciales y datos de entrenamiento podrían quedar expuestos en '
          'redes públicas. Se recomienda encarecidamente usar HTTPS '
          '(https://...).\n\n'
          '¿Quieres continuar sin cifrar igualmente?',
          style: const TextStyle(color: AppTheme.textSecondary, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.warning,
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Continuar sin cifrar'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _test() async {
    if (_testing || _saving) return;
    final host = ApiConfig.normalizeHost(_ctrl.text);
    if (host.isEmpty) {
      setState(() {
        _ok = false;
        _status =
            'Dirección no válida. Usa IP:puerto o dominio HTTPS (ej. https://gym.ejemplo.com)';
      });
      return;
    }
    setState(() {
      _testing = true;
      _status = null;
      _ok = null;
    });
    final reachable = await ApiConfig.isReachable(
      host,
      timeout: const Duration(seconds: 4),
    );
    if (!mounted) return;
    setState(() {
      _testing = false;
      _ok = reachable;
      _status = reachable
          ? 'Conexión correcta ($host)'
          : 'No responde. Revisa la dirección, que el PC tenga '
              'CarviGym abierto y que ambos estéis en la misma Wi-Fi.';
    });
  }

  Future<void> _discover() async {
    if (_testing || _saving) return;
    setState(() {
      _testing = true;
      _status = 'Buscando en tu red...';
      _ok = null;
    });
    final found = await ServerDiscovery.find();
    if (!mounted) return;
    setState(() {
      _testing = false;
      if (found != null) {
        _ctrl.text = found;
        _ok = true;
        _status = 'Servidor encontrado en $found. Pulsa Guardar.';
      } else {
        _ok = false;
        _status =
            'No se encontró ningún servidor. Comprueba que CarviGym está abierto en el PC '
            'y que ambos estáis en la misma red.';
      }
    });
  }

  Future<void> _save() async {
    if (_saving || _testing || _confirming) return;
    final host = ApiConfig.normalizeHost(_ctrl.text);
    if (host.isEmpty) {
      setState(() {
        _ok = false;
        _status =
            'Dirección no válida. Introduce una IP:puerto, un dominio HTTPS o usa la predeterminada';
      });
      return;
    }

    if (ApiConfig.isCleartextRemoteHost(host)) {
      _confirming = true;
      final confirmed = await _confirmCleartextRemote(host);
      _confirming = false;
      if (!mounted || !confirmed) return;
    }

    setState(() {
      _saving = true;
      _status = null;
      _ok = null;
    });

    final previous = ApiConfig.host;
    final previousOrigin = ApiConfig.baseUrl;
    await ApiConfig.setHost(host);
    if (!mounted) return;

    if (LocalServer.isSupported && ApiConfig.isLoopbackHost(host)) {
      setState(() {
        _ok = null;
        _status = 'Iniciando el servidor local...';
      });
      final started = await LocalServer.ensureRunning();
      if (!started) {
        if (previous != host) {
          await ApiConfig.setHost(previous);
        }
        if (!mounted) return;
        setState(() {
          _saving = false;
          _ok = false;
          _status =
              LocalServer.lastError ?? 'No se pudo iniciar el servidor local';
        });
        return;
      }
      if (!mounted) return;
    }

    if (previous != host) {
      await ApiConfig.clearPinnedInstanceId();
      if (!mounted) return;
    }
    if (!host.startsWith('https://') && ApiConfig.isPrivateLanHost(host)) {
      await ApiConfig.pinServerInstanceFromHealth(
        host,
        timeout: const Duration(milliseconds: 900),
      );
      if (!mounted) return;
    }

    // AuthNotifier.logout() clears local tokens & state immediately before best-effort
    // server revocation against the previous origin (capped to 2.5s), so GoRouter's
    // redirect to /login already sees the new host and local server ready.
    if (previous != host && ref.read(currentUserIdProvider) != null) {
      await ref
          .read(authStateProvider.notifier)
          .logout(revokeBaseUrl: previousOrigin);
      if (!mounted) return;
    }

    if (mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final port = ApiConfig.port;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        backgroundColor: AppTheme.card,
        title: const Text('Servidor'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _ctrl,
                enabled: !_saving,
                decoration: const InputDecoration(
                  labelText: 'Dirección (IP:puerto o HTTPS)',
                  hintText: '192.168.1.50:8080 o https://gym.ejemplo.com',
                ),
              ),
              if (_isCleartextRemoteInput) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.warning.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppTheme.warning.withValues(alpha: 0.55),
                    ),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 18,
                        color: AppTheme.warning,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Servidor público sin cifrar (HTTP). Usa https:// para proteger tu sesión.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.warning,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 8),
              if (ServerDiscovery.isSupported && !LocalServer.isSupported)
                OutlinedButton.icon(
                  onPressed: (_testing || _saving) ? null : _discover,
                  icon: const Icon(Icons.wifi_find_rounded),
                  label: const Text('Buscar automáticamente'),
                ),
              TextButton(
                onPressed:
                    _saving ? null : () => _ctrl.text = ApiConfig.defaultHost,
                child:
                    Text('Usar la predeterminada (${ApiConfig.defaultHost})'),
              ),
              if (_status != null)
                Text(
                  _status!,
                  style: TextStyle(
                    color: _ok == true
                        ? AppTheme.success
                        : _ok == false
                            ? AppTheme.error
                            : AppTheme.textSecondary,
                    fontSize: 13,
                  ),
                ),
              if (_lanIps.isNotEmpty) ...[
                const Divider(height: 24),
                const Text(
                  'Instalar en el móvil',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Escanea con la cámara del móvil (misma Wi-Fi) para descargar la app.',
                  style:
                      TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 12),
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: QrImageView(
                      data: 'http://${_lanIps.first}:$port/download/android',
                      size: 190,
                      backgroundColor: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Center(
                  child: SelectableText(
                    'http://${_lanIps.first}:$port/download/android',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Después, en la app del móvil usa este servidor:',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                for (final ip in _lanIps)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: SelectableText(
                      '$ip:$port',
                      style: const TextStyle(fontSize: 16),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.copy, size: 18),
                      tooltip: 'Copiar dirección',
                      onPressed: _saving
                          ? null
                          : () {
                              Clipboard.setData(
                                ClipboardData(text: '$ip:$port'),
                              );
                              if (mounted) {
                                setState(() {
                                  _ok = true;
                                  _status = 'Dirección copiada: $ip:$port';
                                });
                              }
                            },
                    ),
                  ),
                const Text(
                  'El móvil debe estar en la misma Wi-Fi y CarviGym abierto en el PC.',
                  style:
                      TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: (_testing || _saving) ? null : _test,
            child: _testing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Probar'),
          ),
          ElevatedButton(
            onPressed: (_saving || _testing) ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Guardar'),
          ),
        ],
      ),
    );
  }
}
