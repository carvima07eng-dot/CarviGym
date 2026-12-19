import 'package:flutter/material.dart';

import '../../services/pending_set_queue.dart';

/// Confirmed volume and records remain server-authoritative during an outage.
class SetSyncBanner extends StatelessWidget {
  final PendingSetQueue queue;
  final Map<int, String> exercises;

  const SetSyncBanner(
      {super.key, required this.queue, required this.exercises});

  Future<void> _remove(BuildContext context, String operationId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Quitar la primera serie pendiente?'),
        content: const Text('Si ya se guardó en el servidor, seguirá allí. '
            'Si no llegó a guardarse, perderás esta serie.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Quitar')),
        ],
      ),
    );
    if (confirmed == true) await queue.removeFirst(operationId);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: queue,
        builder: (context, _) {
          final entries = queue.pending;
          if (entries.isEmpty ||
              (queue.busy && queue.error == null && entries.length == 1)) {
            return const SizedBox.shrink();
          }
          final first = entries.first;
          final name =
              exercises[first.exerciseId] ?? 'Ejercicio #${first.exerciseId}';
          return Card(
            key: const Key('pending_set_banner'),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      queue.busy
                          ? 'Sincronizando series…'
                          : 'Series pendientes de sincronizar · ${entries.length}',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text('$name · ${first.weight} kg × ${first.reps}'),
                  if (!queue.persistent)
                    const Text(
                        'Solo en memoria. Mantén la aplicación abierta.'),
                  if (queue.error != null && !queue.busy) Text(queue.error!),
                  if (!queue.busy)
                    Wrap(
                      children: [
                        TextButton.icon(
                          icon: const Icon(Icons.sync),
                          onPressed: queue.retry,
                          label: const Text('Sincronizar ahora'),
                        ),
                        TextButton(
                          onPressed: () => _remove(context, first.operationId!),
                          child: const Text('Quitar de la cola'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          );
        },
      );
}
