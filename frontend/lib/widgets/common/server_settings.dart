import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../config/api_config.dart';
import '../../config/theme.dart';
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
    icon: const Icon(Icons.dns_outlined, size: 16, color: AppTheme.textSecondary),
    label: Text('Servidor: ${ApiConfig.host}',
      style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
  );
}

Future<void> showServerSettingsDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _ServerSettingsDialog());

class _ServerSettingsDialog extends StatefulWidget {
  const _ServerSettingsDialog();

  @override
  State<_ServerSettingsDialog> createState() => _ServerSettingsDialogState();
}

class _ServerSettingsDialogState extends State<_ServerSettingsDialog> {
  late final TextEditingController _ctrl = TextEditingController(text: ApiConfig.host);
  String? _status;
  bool? _ok;
  bool _testing = false;
  List<String> _lanIps = const [];

  @override
  void initState() {
    super.initState();
    if (LocalServer.isSupported) {
      LocalServer.lanAddresses().then((ips) { if (mounted) setState(() => _lanIps = ips); });
    }
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  Future<void> _test() async {
    final host = ApiConfig.normalizeHost(_ctrl.text);
    setState(() { _testing = true; _status = null; _ok = null; });
    try {
      final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 4),
        receiveTimeout: const Duration(seconds: 4)));
      await dio.get('http://$host/api/exercises');
      setState(() { _ok = true; _status = 'Conexión correcta'; });
    } catch (_) {
      setState(() { _ok = false; _status = 'No responde. Revisa la IP, que el PC tenga '
          'CarviGym abierto y que ambos estéis en la misma Wi-Fi.'; });
    }
    if (mounted) setState(() => _testing = false);
  }

  Future<void> _discover() async {
    setState(() { _testing = true; _status = 'Buscando en tu red...'; _ok = null; });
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
        _status = 'No se encontró ningún servidor. Comprueba que CarviGym está abierto en el PC '
            'y que ambos estáis en la misma red.';
      }
    });
  }

  Future<void> _save() async {
    await ApiConfig.setHost(_ctrl.text);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: AppTheme.card,
    title: const Text('Servidor'),
    content: SingleChildScrollView(child: Column(
      mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(controller: _ctrl,
          decoration: const InputDecoration(labelText: 'Dirección (IP:puerto)',
            hintText: '192.168.1.50:8080')),
        const SizedBox(height: 8),
        if (ServerDiscovery.isSupported && !LocalServer.isSupported)
          OutlinedButton.icon(onPressed: _testing ? null : _discover,
            icon: const Icon(Icons.wifi_find_rounded), label: const Text('Buscar automáticamente')),
        TextButton(onPressed: () => _ctrl.text = ApiConfig.defaultHost,
          child: Text('Usar la predeterminada (${ApiConfig.defaultHost})')),
        if (_status != null) Text(_status!,
          style: TextStyle(color: _ok == true ? AppTheme.success : AppTheme.error, fontSize: 13)),
        if (_lanIps.isNotEmpty) ...[
          const Divider(height: 24),
          const Text('Instalar en el móvil', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          const SizedBox(height: 4),
          const Text('Escanea con la cámara del móvil (misma Wi-Fi) para descargar la app.',
            style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
          const SizedBox(height: 12),
          Center(child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
            child: QrImageView(data: 'http://${_lanIps.first}:8080/download/android',
              size: 190, backgroundColor: Colors.white),
          )),
          const SizedBox(height: 6),
          Center(child: SelectableText('http://${_lanIps.first}:8080/download/android',
            style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary))),
          const SizedBox(height: 16),
          const Text('Después, en la app del móvil usa este servidor:',
            style: TextStyle(fontWeight: FontWeight.w600)),
          for (final ip in _lanIps) ListTile(
            dense: true, contentPadding: EdgeInsets.zero,
            title: SelectableText('$ip:8080', style: const TextStyle(fontSize: 16)),
            trailing: IconButton(icon: const Icon(Icons.copy, size: 18),
              onPressed: () => Clipboard.setData(ClipboardData(text: '$ip:8080'))),
          ),
          const Text('El móvil debe estar en la misma Wi-Fi y CarviGym abierto en el PC.',
            style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
        ],
      ])),
    actions: [
      TextButton(onPressed: _testing ? null : _test,
        child: _testing
          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
          : const Text('Probar')),
      ElevatedButton(onPressed: _save, child: const Text('Guardar')),
    ],
  );
}
