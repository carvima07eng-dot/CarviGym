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
  List<String> _lanIps = const [];

  static bool _isLocalHost(String host) =>
      host == 'localhost' ||
      host.startsWith('localhost:') ||
      host == '127.0.0.1' ||
      host.startsWith('127.0.0.1:');

  @override
  void initState() {
    super.initState();
    if (LocalServer.isSupported) {
      LocalServer.lanAddresses().then((ips) {
        if (mounted) setState(() => _lanIps = ips);
      });
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _test() async {
    final host = ApiConfig.normalizeHost(_ctrl.text);
    if (host.isEmpty) {
      setState(() {
        _ok = false;
        _status = 'Introduce una dirección válida (IP:puerto)';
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
          ? 'Conexión correcta'
          : 'No responde. Revisa la IP, que el PC tenga '
              'CarviGym abierto y que ambos estéis en la misma Wi-Fi.';
    });
  }

  Future<void> _discover() async {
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
    if (_saving) return;
    final host = ApiConfig.normalizeHost(_ctrl.text);
    if (host.isEmpty) {
      setState(() {
        _ok = false;
        _status = 'Introduce una dirección válida o usa la predeterminada';
      });
      return;
    }
    setState(() {
      _saving = true;
      _status = null;
      _ok = null;
    });

    final previous = ApiConfig.host;
    final previousOrigin = ApiConfig.baseUrl;
    await ApiConfig.setHost(host);

    if (LocalServer.isSupported && _isLocalHost(host)) {
      if (mounted) {
        setState(() {
          _ok = null;
          _status = 'Iniciando el servidor local...';
        });
      }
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
    }

    // AuthNotifier.logout() clears local tokens & state immediately before best-effort
    // server revocation against the previous origin (capped to 2.5s), so GoRouter's
    // redirect to /login already sees the new host and local server ready.
    if (previous != host && ref.read(currentUserIdProvider) != null) {
      await ref
          .read(authStateProvider.notifier)
          .logout(revokeBaseUrl: previousOrigin);
    }

    if (mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final port = ApiConfig.port;
    return AlertDialog(
      backgroundColor: AppTheme.card,
      title: const Text('Servidor'),
      content: SingleChildScrollView(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
            TextField(
                controller: _ctrl,
                decoration: const InputDecoration(
                    labelText: 'Dirección (IP:puerto)',
                    hintText: '192.168.1.50:8080')),
            const SizedBox(height: 8),
            if (ServerDiscovery.isSupported && !LocalServer.isSupported)
              OutlinedButton.icon(
                  onPressed: _testing ? null : _discover,
                  icon: const Icon(Icons.wifi_find_rounded),
                  label: const Text('Buscar automáticamente')),
            TextButton(
                onPressed: () => _ctrl.text = ApiConfig.defaultHost,
                child:
                    Text('Usar la predeterminada (${ApiConfig.defaultHost})')),
            if (_status != null)
              Text(_status!,
                  style: TextStyle(
                      color: _ok == true
                          ? AppTheme.success
                          : _ok == false
                              ? AppTheme.error
                              : AppTheme.textSecondary,
                      fontSize: 13)),
            if (_lanIps.isNotEmpty) ...[
              const Divider(height: 24),
              const Text('Instalar en el móvil',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              const SizedBox(height: 4),
              const Text(
                  'Escanea con la cámara del móvil (misma Wi-Fi) para descargar la app.',
                  style:
                      TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
              const SizedBox(height: 12),
              Center(
                  child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16)),
                child: QrImageView(
                    data: 'http://${_lanIps.first}:$port/download/android',
                    size: 190,
                    backgroundColor: Colors.white),
              )),
              const SizedBox(height: 6),
              Center(
                  child: SelectableText(
                      'http://${_lanIps.first}:$port/download/android',
                      style: const TextStyle(
                          fontSize: 11, color: AppTheme.textSecondary))),
              const SizedBox(height: 16),
              const Text('Después, en la app del móvil usa este servidor:',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              for (final ip in _lanIps)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: SelectableText('$ip:$port',
                      style: const TextStyle(fontSize: 16)),
                  trailing: IconButton(
                    icon: const Icon(Icons.copy, size: 18),
                    tooltip: 'Copiar dirección',
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: '$ip:$port'));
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
                      TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
            ],
          ])),
      actions: [
        TextButton(
            onPressed: (_testing || _saving) ? null : _test,
            child: _testing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Probar')),
        ElevatedButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Guardar'),
        ),
      ],
    );
  }
}
