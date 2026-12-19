import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../models/workout.dart';
import '../models/workout_set.dart';
import '../repositories/api_client.dart';
import '../services/safe_storage.dart';
/// FIFO outbox for an active workout. The same operation id travels with every
/// attempt, including a retry after the app dies between commit and response.
class PendingSetQueue extends ChangeNotifier {
  final Workout workout;
  final FlutterSecureStorage storage;
  final Future<WorkoutSet> Function(int, WorkoutSetRequest) send;
  final void Function(WorkoutSet) onSaved;
  final bool Function() isCurrent;
  final String _key;
  final _pending = <WorkoutSetRequest>[];
  static final _random = Random.secure();
  bool _disposed = false;
  bool _busy = false;
  bool _persistent = true;
  bool _blocked = false; // definitive failure: visible, manual retry/remove only
  String? _error;
  Timer? _timer;
  int _delaySeconds = 5;
  PendingSetQueue({
    required this.workout,
    required this.storage,
    required this.send,
    required this.onSaved,
    required this.isCurrent,
    required String server,
  }) : _key =
            'pending_sets_v1_${base64Url.encode(utf8.encode(server))}_${workout.userId}_${workout.id}';
  bool get busy => _busy;
  bool get persistent => _persistent;
  bool get hasPending => _pending.isNotEmpty;
  List<WorkoutSetRequest> get pending => List.unmodifiable(_pending);
  String? get error => _error;
  bool get _active => !_disposed && isCurrent();
  void _update() {
    if (!_disposed) notifyListeners();
  }
  /// Restore only after the backend has identified the current workout. Session
  /// start prevents stale writes after an in-memory demo server restarts.
  Future<void> restore() async {
    if (_busy || hasPending || _disposed) return;
    _busy = true;
    try {
      final raw = await storage.read(key: _key);
      if (raw == null || _disposed) return;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (data['startedAt'] != workout.startedAt) return;
      final restored = (data['requests'] as List)
          .cast<Map<String, dynamic>>()
          .map(WorkoutSetRequest.fromJson)
          .toList();
      if (restored.length > 80 ||
          restored.any((r) =>
              !RegExp(r'^[0-9a-f]{32}$').hasMatch(r.operationId ?? ''))) {
        throw const FormatException();
      }
      _pending.addAll(restored);
    } catch (_) {
      _error = 'No se pudieron leer las series pendientes de este dispositivo.';
      _persistent = false;
    } finally {
      _busy = false;
      _update();
      if (_active && hasPending) {
        _scheduleRetry(const Duration(milliseconds: 250));
      }
    }
  }
  Future<void> _persist() async {
    try {
      if (_pending.isEmpty) {
        await storage.delete(key: _key);
        _persistent = true;
      } else {
        final data = jsonEncode({
          'startedAt': workout.startedAt,
          'requests': _pending.map((r) => r.toJson()).toList(),
        });
        await storage.write(key: _key, value: data);
        final persisted = await storage.read(key: _key);
        var durable = true;
        final s = storage;
        if (s is SafeStorage) {
          durable = s.isDurablyPersistent;
        }
        _persistent = persisted == data && durable;
      }
    } catch (_) {
      _persistent = false;
    }
  }
  /// Null means queued. The caller must not celebrate or count a PR yet.
  Future<WorkoutSet?> submit(WorkoutSetRequest request) async {
    if (!_active) {
      throw const SetSyncException('No hay una sesión activa para guardar esta serie.');
    }
    if (_pending.length >= 80) {
      throw const SetSyncException('Sincroniza las series antes de añadir más.');
    }
    final id = List.generate(
            16, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
    final entry =
        WorkoutSetRequest.fromJson({...request.toJson(), 'operationId': id});
    final wasEmpty = _pending.isEmpty;
    _pending.add(entry);
    _update();
    await _persist();
    if (_busy || !wasEmpty) {
      // A worker or scheduled retry will drain the queue.
      if (_timer == null) _scheduleRetry(const Duration(milliseconds: 250));
      return null;
    }
    _busy = true;
    _update();
    try {
      return await _sendFirst(initial: true);
    } finally {
      _busy = false;
      _update();
      if (_active && hasPending && _timer == null) {
        _scheduleRetry(const Duration(milliseconds: 250));
      }
    }
  }

  static bool _transient(Object error) {
    if (error is! DioException) return false;
    final code = error.response?.statusCode;
    if (code != null) return code >= 500 || code == 408 || code == 429;
    return error.type != DioExceptionType.badCertificate &&
        error.type != DioExceptionType.cancel;
  }

  static bool _isAuthError(Object error) =>
      error is DioException && error.response?.statusCode == 401;

  static bool _isDefinitiveClientError(Object error) {
    if (error is! DioException) return false;
    final code = error.response?.statusCode;
    return code != null && code >= 400 && code < 500 && code != 408 && code != 429;
  }
  Future<WorkoutSet?> _sendFirst({required bool initial}) async {
    final entry = _pending.first;
    WorkoutSet saved;
    try {
      saved = await send(workout.id, entry);
      if (saved.id <= 0 || saved.exerciseId != entry.exerciseId) {
        throw const SetSyncException('No se pudo confirmar la serie.');
      }
    } catch (e) {
      if (!_active) return null;
      if (_transient(e)) {
        _error = 'Se reintentará automáticamente.';
        _blocked = false;
        _timer?.cancel();
        _timer = Timer(Duration(seconds: _delaySeconds), _drain);
        _delaySeconds = min(60, _delaySeconds * 2);
      } else if (_isAuthError(e)) {
        // 401/reauth: keep idempotent operation, never drop, never auto-loop.
        _error = 'Sesión no autorizada. Inicia sesión y pulsa "Sincronizar ahora".';
        _blocked = true;
        _timer?.cancel();
        _timer = null;
      } else if (_isDefinitiveClientError(e)) {
        if (initial) {
          // A definitive validation error belongs to the form, not the queue.
          _pending.removeAt(0);
          _error = null;
          _blocked = false;
          _timer?.cancel();
          _timer = null;
          await _persist();
          rethrow;
        }
        _error = e is SetSyncException ? e.message : apiErrorMessage(e);
        _blocked = true; // visible, manual remove/retry only
        _timer?.cancel();
        _timer = null;
      } else {
        // Unknown/inconclusive failure: keep queued; normal retry scheduling applies.
        _error = e is SetSyncException ? e.message : apiErrorMessage(e);
        _blocked = false;
        _timer?.cancel();
        _timer = null;
      }
      return null;
    }
    if (!_active) return saved;
    _pending.removeAt(0);
    _error = null;
    _blocked = false;
    _delaySeconds = 5;
    onSaved(saved);
    await _persist();
    return saved;
  }
  void _scheduleRetry(Duration delay) {
    if (!_active || !hasPending || _blocked) return;
    _timer?.cancel();
    _timer = Timer(delay, _drain);
  }

  Future<void> retry() async {
    _blocked = false; // manual action: allow one attempt
    await _drain();
  }

  Future<void> _drain() async {
    if (!_active || !hasPending) return;
    if (_busy) {
      _scheduleRetry(const Duration(seconds: 2));
      return;
    }
    _timer?.cancel();
    _busy = true;
    _update();
    try {
      while (_active && hasPending) {
        if (await _sendFirst(initial: false) == null) break;
      }
    } finally {
      _busy = false;
      _update();
      if (_active && hasPending && _timer == null) {
        _scheduleRetry(Duration(seconds: _delaySeconds));
      }
    }
  }
  Future<void> clear({bool force = false}) async {
    if (!_active) return;
    if (_busy && !force) return;
    _timer?.cancel();
    _timer = null;
    _busy = true;
    _pending.clear();
    _error = null;
    _blocked = false;
    _delaySeconds = 5;
    _update();
    try {
      await storage.delete(key: _key);
      _persistent = true;
    } catch (_) {
      _persistent = false;
    }
    _busy = false;
    _update();
  }
  /// Used after explicit user confirmation when the server rejects an entry.
  Future<void> removeFirst(String operationId) async {
    if (!_active ||
        _busy ||
        !hasPending ||
        _pending.first.operationId != operationId) {
      return;
    }
    _timer?.cancel();
    _timer = null;
    _busy = true;
    _pending.removeAt(0);
    _error = null;
    _blocked = false;
    _delaySeconds = 5;
    _update();
    await _persist();
    _busy = false;
    _update();
    await retry();
  }
  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
class SetSyncException implements Exception {
  final String message;
  const SetSyncException(this.message);
}
