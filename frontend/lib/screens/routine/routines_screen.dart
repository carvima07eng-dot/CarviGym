import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../providers/routine_provider.dart';
import '../coach/coach_screen.dart' show showCoachRoutineSheet;
import '../../widgets/common/loading_widget.dart';

class RoutinesScreen extends ConsumerStatefulWidget {
  const RoutinesScreen({super.key});
  @override
  ConsumerState<RoutinesScreen> createState() => _RoutinesScreenState();
}

class _RoutinesScreenState extends ConsumerState<RoutinesScreen> with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;

  @override
  void initState() { super.initState(); _tabCtrl = TabController(length: 2, vsync: this); }
  @override
  void dispose() { _tabCtrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Rutinas'),
      bottom: TabBar(controller: _tabCtrl, tabs: const [
        Tab(text: 'Mis Rutinas'), Tab(text: 'Públicas'),
      ]),
    ),
    floatingActionButton: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
      FloatingActionButton.extended(
        heroTag: 'routine-ai',
        backgroundColor: AppTheme.accent,
        foregroundColor: AppTheme.background,
        onPressed: () => showCoachRoutineSheet(context),
        icon: const Icon(Icons.auto_awesome_rounded),
        label: const Text('Crear con IA', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      const SizedBox(height: 12),
      FloatingActionButton(
        heroTag: 'routine-new',
        backgroundColor: AppTheme.primary,
        onPressed: () => context.go('/routines/create'),
        child: const Icon(Icons.add),
      ),
    ]),
    body: TabBarView(controller: _tabCtrl, children: [
      _myRoutines(), _publicRoutines(),
    ]),
  );

  Widget _myRoutines() {
    final routines = ref.watch(myRoutinesProvider);
    return routines.when(
      loading: () => const LoadingWidget(),
      error: (e, _) => Center(child: Text('$e')),
      data: (list) {
        if (list.isEmpty) return const Center(child: Text('No tienes rutinas'));
        return ListView.builder(padding: const EdgeInsets.all(16), itemCount: list.length,
          itemBuilder: (_, i) {
            final r = list[i];
            return Card(child: ListTile(
              title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('${r.exercises.length} ${r.exercises.length == 1 ? 'ejercicio' : 'ejercicios'}',
                style: const TextStyle(color: AppTheme.textSecondary)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go('/routines/${r.id}'),
            ));
          });
      },
    );
  }

  Widget _publicRoutines() {
    final routines = ref.watch(publicRoutinesProvider(null));
    return routines.when(
      loading: () => const LoadingWidget(),
      error: (e, _) => Center(child: Text('$e')),
      data: (result) {
        if (result.content.isEmpty) return const Center(child: Text('No hay rutinas públicas'));
        return ListView.builder(padding: const EdgeInsets.all(16), itemCount: result.content.length,
          itemBuilder: (_, i) {
            final r = result.content[i];
            return Card(child: ListTile(
              title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('por ${r.creatorUsername} | ${r.exercises.length} ejercicios | '
                '${r.timesImported} importaciones'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go('/routines/${r.id}'),
            ));
          });
      },
    );
  }
}
