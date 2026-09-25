import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../config/theme.dart';
import '../../providers/ranking_provider.dart';
import '../../widgets/common/loading_widget.dart';

class RankingScreen extends ConsumerStatefulWidget {
  const RankingScreen({super.key});
  @override
  ConsumerState<RankingScreen> createState() => _RankingScreenState();
}

class _RankingScreenState extends ConsumerState<RankingScreen> with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  String _selectedMuscle = 'CHEST';
  static const muscles = ['CHEST', 'BACK', 'SHOULDERS', 'QUADRICEPS', 'BICEPS', 'TRICEPS'];

  @override
  void initState() { super.initState(); _tabCtrl = TabController(length: 2, vsync: this); }
  @override
  void dispose() { _tabCtrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Ranking'),
      bottom: TabBar(controller: _tabCtrl, tabs: const [
        Tab(text: 'Mis Rangos'), Tab(text: 'Leaderboard'),
      ]),
    ),
    body: TabBarView(controller: _tabCtrl, children: [_myRanks(), _leaderboard()]),
  );

  Widget _myRanks() {
    final ranks = ref.watch(myRanksProvider);
    return ranks.when(
      loading: () => const LoadingWidget(),
      error: (e, _) => Center(child: Text('Error: $e')),
      data: (list) {
        if (list.isEmpty) return const Center(child: Text('Aún no tienes rangos'));
        return ListView.builder(
          padding: const EdgeInsets.all(16), itemCount: list.length,
          itemBuilder: (_, i) {
            final r = list[i];
            return Card(child: ListTile(
              leading: _rankIcon(r.currentRank),
              title: Text(r.muscleGroup),
              subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${r.currentRank} | ${r.rankPoints} pts'),
                if (r.nextRankPoints != null) ...[
                  const SizedBox(height: 4),
                  LinearProgressIndicator(value: r.progressToNextRank.clamp(0.0, 1.0),
                    backgroundColor: AppTheme.surface, color: AppTheme.primary),
                ],
              ]),
              trailing: Text('1RM: ${r.best1RM.toStringAsFixed(1)} kg',
                style: const TextStyle(color: AppTheme.accent)),
            ));
          },
        );
      },
    );
  }

  Widget _leaderboard() {
    final lb = ref.watch(leaderboardProvider(_selectedMuscle));
    return Column(children: [
      SizedBox(height: 50,
        child: ListView(scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(8),
          children: muscles.map((m) => Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(label: Text(m, style: const TextStyle(fontSize: 11)),
              selected: _selectedMuscle == m,
              selectedColor: AppTheme.primary,
              onSelected: (_) => setState(() => _selectedMuscle = m)),
          )).toList()),
      ),
      Expanded(child: lb.when(
        loading: () => const LoadingWidget(),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (list) => list.isEmpty
          ? const Center(child: Text('Nadie tiene rango en este grupo todavía',
              style: TextStyle(color: AppTheme.textSecondary)))
          : ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: list.length,
          itemBuilder: (_, i) {
            final r = list[i];
            return Card(child: ListTile(
              leading: CircleAvatar(backgroundColor: _podiumColor(r.position - 1),
                child: Text('${r.position}', style: const TextStyle(fontWeight: FontWeight.bold))),
              title: Text(r.displayName ?? r.username),
              subtitle: Text('${r.currentRank} | ${r.rankPoints} pts'),
              trailing: Text('${r.best1RM.toStringAsFixed(1)} kg'),
            ));
          },
        ),
      )),
    ]);
  }

  Widget _rankIcon(String rank) {
    Color color = AppTheme.textSecondary;
    if (rank.startsWith('GOLD')) {
      color = Colors.amber;
    } else if (rank.startsWith('SILVER')) {
      color = Colors.grey.shade300;
    } else if (rank.startsWith('BRONZE')) {
      color = Colors.brown;
    } else if (rank.startsWith('PLATINUM')) {
      color = Colors.cyan;
    } else if (rank == 'DIAMOND') {
      color = Colors.blueAccent;
    } else if (rank == 'ELITE') {
      color = Colors.purpleAccent;
    }
    return CircleAvatar(backgroundColor: color.withValues(alpha: 0.2),
      child: Icon(Icons.military_tech, color: color));
  }

  Color _podiumColor(int i) => switch (i) {
    0 => Colors.amber, 1 => Colors.grey.shade400, 2 => Colors.brown, _ => AppTheme.surface,
  };
}
