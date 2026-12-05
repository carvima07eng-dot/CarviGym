import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../config/tokens.dart';
import '../../models/gamification.dart';
import '../../models/organization.dart';
import '../../providers/auth_provider.dart';
import '../../providers/exercise_provider.dart';
import '../../providers/gamification_provider.dart';
import '../../providers/organization_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/gamification_repository.dart';
import '../../repositories/organization_repository.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/ui/ui.dart';

String formatChallengeMetricValue(String? metric, double value) => switch (metric?.toLowerCase()) {
      'max_weight' => '${value.toStringAsFixed(1)} kg',
      'total_volume' => '${value.toStringAsFixed(0)} kg',
      'total_workouts' => '${value.toStringAsFixed(0)} entrenos',
      'total_steps' => '${value.toStringAsFixed(0)} pasos',
      'wellness_checkins' => '${value.toStringAsFixed(0)} check-ins',
      'club_checkins' => '${value.toStringAsFixed(0)} asistencias',
      _ => value.toStringAsFixed(0),
    };

String challengeMetricLabel(String? metric) => switch (metric?.toLowerCase()) {
      'max_weight' => 'Peso máximo',
      'total_volume' => 'Volumen total',
      'total_workouts' => 'Entrenamientos',
      'total_steps' => 'Pasos totales',
      'wellness_checkins' => 'Check-ins bienestar',
      'club_checkins' => 'Asistencias al club',
      _ => metric ?? '',
    };

String challengeTypeLabel(String type) => switch (type.toUpperCase()) {
      'WEEKLY' => 'Semanal',
      'MONTHLY' => 'Mensual',
      'CUSTOM' => 'Personalizado',
      _ => type,
    };

class ChallengesScreen extends ConsumerWidget {
  const ChallengesScreen({super.key});

  void _openCreateDialog(BuildContext context) {
    showObsidianSheet<void>(
      context: context,
      useRootNavigator: true,
      maxWidth: 580,
      builder: (_) => const _CreateChallengeSheet(),
    );
  }

  Future<void> _refresh(WidgetRef ref) async {
    try {
      await ref.refresh(challengesProvider.future).then<void>((_) {});
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = BrandTheme.of(context);
    final challenges = ref.watch(challengesProvider);
    final viewportW = MediaQuery.sizeOf(context).width;
    final isMobileShell = AppBreakpoints.isMobile(viewportW);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Desafíos', maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      floatingActionButton: Padding(
        padding: EdgeInsets.only(bottom: isMobileShell ? 92 : 0),
        child: FloatingActionButton.extended(
          onPressed: () => _openCreateDialog(context),
          backgroundColor: brand.primary,
          foregroundColor: brand.onPrimary,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Crear desafío', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
      ),
      body: HeroAtmosphere(
        height: 220,
        intensity: 0.65,
        child: challenges.when(
          loading: () => const ResponsiveContainer(
            maxWidth: 1080,
            child: ListCardsSkeleton(count: 4, height: 140),
          ),
          error: (e, _) => ResponsiveContainer(
            maxWidth: 1080,
            child: ErrorState(
              apiErrorMessage(e),
              onRetry: () => ref.invalidate(challengesProvider),
            ),
          ),
          data: (list) {
            if (list.isEmpty) {
              return ResponsiveContainer(
                maxWidth: 1080,
                child: EmptyState(
                  icon: Icons.flag_rounded,
                  title: 'No hay desafíos activos',
                  message:
                      'Crea un reto con amigos o espera a los nuevos desafíos semanales y de tu club.',
                  actionLabel: 'Crear desafío',
                  onAction: () => _openCreateDialog(context),
                ),
              );
            }
            return RefreshIndicator(
              color: brand.primary,
              backgroundColor: AppTheme.card,
              onRefresh: () => _refresh(ref),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final useTwoCol = constraints.maxWidth >= 840;
                  if (useTwoCol) {
                    final rowCount = (list.length + 1) ~/ 2;
                    return ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 110),
                      itemCount: rowCount,
                      itemBuilder: (_, rowIdx) {
                        final leftIdx = rowIdx * 2;
                        final rightIdx = leftIdx + 1;
                        return ResponsiveContainer(
                          maxWidth: 1120,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: _ChallengeCard(
                                    key: ValueKey('challenge-${list[leftIdx].id}'),
                                    challenge: list[leftIdx],
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: rightIdx < list.length
                                      ? _ChallengeCard(
                                          key: ValueKey('challenge-${list[rightIdx].id}'),
                                          challenge: list[rightIdx],
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  }

                  return ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(16, 12, 16, isMobileShell ? 184 : 110),
                    itemCount: list.length,
                    itemBuilder: (_, i) => ResponsiveContainer(
                      maxWidth: 760,
                      child: _ChallengeCard(
                        key: ValueKey('challenge-${list[i].id}'),
                        challenge: list[i],
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ChallengeCard extends ConsumerStatefulWidget {
  final Challenge challenge;
  const _ChallengeCard({super.key, required this.challenge});

  @override
  ConsumerState<_ChallengeCard> createState() => _ChallengeCardState();
}

class _ChallengeCardState extends ConsumerState<_ChallengeCard> {
  bool _joining = false;

  String get _metricSummary {
    final c = widget.challenge;
    final label = challengeMetricLabel(c.targetMetric);
    if (c.targetExerciseName != null) return '$label · ${c.targetExerciseName!}';
    if (c.targetMuscleGroup != null) return '$label · ${muscleName(c.targetMuscleGroup!)}';
    if (c.targetMetric == 'total_steps' ||
        c.targetMetric == 'wellness_checkins' ||
        c.targetMetric == 'club_checkins') {
      return label;
    }
    return '$label · Cualquier ejercicio';
  }

  Future<void> _join() async {
    if (_joining) return;
    setState(() => _joining = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(gamificationRepositoryProvider).joinChallenge(widget.challenge.id);
      if (!mounted) return;
      AppTheme.impact();
      ref.invalidate(challengesProvider);
      if (widget.challenge.organizationId != null) {
        ref.invalidate(orgChallengesProvider(widget.challenge.organizationId!));
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          errorSnackBar(apiErrorMessage(e)),
        );
      }
    }
    if (mounted) setState(() => _joining = false);
  }

  void _openLeaderboard() {
    showObsidianSheet<void>(
      context: context,
      useRootNavigator: true,
      maxWidth: 620,
      builder: (_) => _ChallengeLeaderboardSheet(challenge: widget.challenge),
    );
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final c = widget.challenge;
    final end = c.endDate != null ? DateTime.tryParse(c.endDate!) : null;
    final isOrg = c.scope.toUpperCase() == 'ORGANIZATION';
    final isCustom = c.type.toUpperCase() == 'CUSTOM';
    final hasTarget = c.targetValue != null && c.targetValue!.isFinite && c.targetValue! > 0;
    final rawProgress = hasTarget ? ((c.myProgress ?? 0) / c.targetValue!) : null;
    final progressRatio =
        rawProgress == null ? null : (rawProgress.isFinite ? rawProgress.clamp(0.0, 1.0) : 0.0);

    final icon = switch (c.type.toUpperCase()) {
      'WEEKLY' => Icons.date_range_rounded,
      'CUSTOM' => isOrg ? Icons.apartment_rounded : Icons.auto_awesome_rounded,
      _ => Icons.calendar_month_rounded,
    };

    return AppCard(
      onTap: _openLeaderboard,
      glow: c.joined ? brand.secondary : (isOrg ? brand.primary : null),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconBadge(
                icon,
                size: 38,
                gradient: isOrg ? brand.brandGradient : AppTheme.successGradient,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.title,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _Pill(
                          text: challengeTypeLabel(c.type),
                          color: isCustom ? brand.secondary : brand.primary,
                        ),
                        if (isOrg)
                          _Pill(
                            icon: Icons.apartment_rounded,
                            text: c.organizationName?.trim().isNotEmpty == true
                                ? c.organizationName!
                                : 'Club',
                            color: brand.primary,
                          ),
                        if (isOrg && c.isDepartmentTeamMode)
                          const _Pill(
                            icon: Icons.groups_rounded,
                            text: 'Departamentos',
                            color: AppTheme.hot,
                          ),
                        if (c.rewardXp != null && c.rewardXp! > 0)
                          _Pill(
                            icon: Icons.bolt_rounded,
                            text: '+${c.rewardXp} XP',
                            color: AppTheme.warning,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(c.description, style: const TextStyle(color: AppTheme.textSecondary, height: 1.35)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              _info(Icons.track_changes_rounded, _metricSummary),
              if (hasTarget)
                _info(
                  Icons.flag_outlined,
                  'Meta: ${formatChallengeMetricValue(c.targetMetric, c.targetValue!)}',
                ),
              _info(Icons.people_outline_rounded, '${c.participantCount} participantes'),
              if (end != null)
                _info(Icons.event_rounded, 'Termina ${DateFormat('dd/MM').format(end)}'),
            ],
          ),
          const SizedBox(height: 14),
          if (c.joined) ...[
            Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: AppTheme.success, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    hasTarget
                        ? 'Tu progreso: ${formatChallengeMetricValue(c.targetMetric, c.myProgress ?? 0)} / ${formatChallengeMetricValue(c.targetMetric, c.targetValue!)}'
                        : 'Tu progreso: ${formatChallengeMetricValue(c.targetMetric, c.myProgress ?? 0)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: _openLeaderboard,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.leaderboard_rounded, size: 16),
                  label: const Text('Ranking', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            if (progressRatio != null) ...[
              const SizedBox(height: 8),
              AnimatedProgressBar(
                value: progressRatio,
                height: 8,
                gradient: c.rewardClaimed ? AppTheme.successGradient : brand.brandGradient,
                semanticLabel: 'Progreso del desafío ${c.title}',
              ),
            ],
            if (c.rewardClaimed) ...[
              const SizedBox(height: 6),
              const Text(
                '¡Objetivo completado · Recompensa XP otorgada!',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.success,
                ),
              ),
            ],
          ] else
            Row(
              children: [
                Expanded(
                  child: GradientButton(
                    label: 'Unirse al desafío',
                    icon: Icons.flag_rounded,
                    loading: _joining,
                    onPressed: _joining ? null : _join,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.outlined(
                  tooltip: 'Ver clasificación',
                  onPressed: _openLeaderboard,
                  icon: const Icon(Icons.leaderboard_rounded),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _info(IconData icon, String text) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppTheme.textSecondary),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
            ),
          ),
        ],
      );
}

class _Pill extends StatelessWidget {
  final IconData? icon;
  final String text;
  final Color color;

  const _Pill({this.icon, required this.text, required this.color});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 11, color: color),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color),
              ),
            ),
          ],
        ),
      );
}

class _ChallengeLeaderboardEntry {
  final int position;
  final int userId;
  final String username;
  final String? displayName;
  final String? profileImageUrl;
  final double currentValue;

  const _ChallengeLeaderboardEntry({
    required this.position,
    required this.userId,
    required this.username,
    this.displayName,
    this.profileImageUrl,
    required this.currentValue,
  });

  String get name =>
      (displayName != null && displayName!.trim().isNotEmpty) ? displayName! : username;

  factory _ChallengeLeaderboardEntry.fromJson(Map<String, dynamic> j) =>
      _ChallengeLeaderboardEntry(
        position: (j['position'] as num?)?.toInt() ?? 0,
        userId: (j['userId'] as num?)?.toInt() ?? 0,
        username: j['username']?.toString() ?? '',
        displayName: j['displayName']?.toString(),
        profileImageUrl: j['profileImageUrl']?.toString(),
        currentValue: (j['currentValue'] as num?)?.toDouble() ?? 0.0,
      );
}

class _ChallengeLeaderboardSheet extends ConsumerStatefulWidget {
  final Challenge challenge;
  const _ChallengeLeaderboardSheet({required this.challenge});

  @override
  ConsumerState<_ChallengeLeaderboardSheet> createState() =>
      _ChallengeLeaderboardSheetState();
}

class _ChallengeLeaderboardSheetState extends ConsumerState<_ChallengeLeaderboardSheet> {
  late Future<List<_ChallengeLeaderboardEntry>> _individualFuture;
  Future<List<DepartmentChallengeStanding>>? _departmentFuture;
  bool _showDepartments = false;

  bool get _hasDepartments =>
      widget.challenge.isDepartmentTeamMode && widget.challenge.organizationId != null;

  @override
  void initState() {
    super.initState();
    _showDepartments = _hasDepartments;
    _reload();
  }

  void _reload() {
    _individualFuture = _fetchIndividual();
    if (_hasDepartments) {
      _departmentFuture = ref
          .read(organizationRepositoryProvider)
          .getChallengeDepartmentLeaderboard(
            widget.challenge.organizationId!,
            widget.challenge.id,
          );
    }
  }

  Future<List<_ChallengeLeaderboardEntry>> _fetchIndividual() async {
    final rows = await ref
        .read(gamificationRepositoryProvider)
        .getChallengeLeaderboardRaw(widget.challenge.id);
    return rows.map(_ChallengeLeaderboardEntry.fromJson).toList();
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final c = widget.challenge;
    final myId = ref.watch(currentUserIdProvider);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.78),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Clasificación', style: AppTheme.display(28)),
                      Text(
                        c.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            if (_hasDepartments) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Departamentos'),
                    selected: _showDepartments,
                    onSelected: (_) => setState(() => _showDepartments = true),
                  ),
                  ChoiceChip(
                    label: const Text('Individual'),
                    selected: !_showDepartments,
                    onSelected: (_) => setState(() => _showDepartments = false),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Flexible(
              child: _showDepartments && _departmentFuture != null
                  ? FutureBuilder<List<DepartmentChallengeStanding>>(
                      future: _departmentFuture,
                      builder: (context, snap) {
                        if (snap.connectionState == ConnectionState.waiting) {
                          return const ListCardsSkeleton(
                            count: 4,
                            height: 66,
                            padding: EdgeInsets.symmetric(vertical: 6),
                          );
                        }
                        if (snap.hasError) {
                          return ErrorState(
                            apiErrorMessage(snap.error!),
                            onRetry: () => setState(_reload),
                          );
                        }
                        final items = snap.data ?? const [];
                        if (items.isEmpty) {
                          return const Padding(
                            padding: EdgeInsets.symmetric(vertical: 24),
                            child: Center(
                              child: Text(
                                'Todavía no hay puntuaciones por departamento.',
                                style: TextStyle(color: AppTheme.textSecondary),
                              ),
                            ),
                          );
                        }
                        return ListView.builder(
                          shrinkWrap: true,
                          itemCount: items.length,
                          itemBuilder: (_, i) {
                            final d = items[i];
                            return AppCard(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              child: Row(
                                children: [
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(minWidth: 32),
                                    child: Text(
                                      '#${d.position}',
                                      style: AppTheme.display(
                                        20,
                                        color: d.position == 1
                                            ? AppTheme.warning
                                            : AppTheme.textMuted,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          d.department,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontWeight: FontWeight.w700),
                                        ),
                                        Text(
                                          '${d.participants} participantes',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: AppTheme.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    formatChallengeMetricValue(c.targetMetric, d.totalScore),
                                    style: AppTheme.display(18, color: brand.secondary).copyWith(
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      },
                    )
                  : FutureBuilder<List<_ChallengeLeaderboardEntry>>(
                      future: _individualFuture,
                      builder: (context, snap) {
                        if (snap.connectionState == ConnectionState.waiting) {
                          return const ListCardsSkeleton(
                            count: 5,
                            height: 66,
                            padding: EdgeInsets.symmetric(vertical: 6),
                          );
                        }
                        if (snap.hasError) {
                          return ErrorState(
                            apiErrorMessage(snap.error!),
                            onRetry: () => setState(_reload),
                          );
                        }
                        final items = snap.data ?? const [];
                        if (items.isEmpty) {
                          return const Padding(
                            padding: EdgeInsets.symmetric(vertical: 24),
                            child: Center(
                              child: Text(
                                'Aún no hay participantes en este desafío.',
                                style: TextStyle(color: AppTheme.textSecondary),
                              ),
                            ),
                          );
                        }
                        return ListView.builder(
                          shrinkWrap: true,
                          itemCount: items.length,
                          itemBuilder: (_, i) {
                            final entry = items[i];
                            final isMe = myId != null && entry.userId == myId;
                            return AppCard(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              glow: isMe ? brand.secondary : null,
                              onTap: () {
                                Navigator.pop(context);
                                context.push('/user/${entry.userId}');
                              },
                              child: Row(
                                children: [
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(minWidth: 32),
                                    child: Text(
                                      '#${entry.position}',
                                      style: AppTheme.display(
                                        20,
                                        color: entry.position == 1
                                            ? AppTheme.warning
                                            : entry.position == 2
                                                ? brand.secondary
                                                : AppTheme.textMuted,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  AvatarWidget(
                                    imageUrl: entry.profileImageUrl,
                                    name: entry.name,
                                    radius: 18,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      isMe ? '${entry.name} (Tú)' : entry.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    formatChallengeMetricValue(c.targetMetric, entry.currentValue),
                                    style: AppTheme.display(18, color: brand.secondary).copyWith(
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreateChallengeSheet extends ConsumerStatefulWidget {
  const _CreateChallengeSheet();

  @override
  ConsumerState<_CreateChallengeSheet> createState() => _CreateChallengeSheetState();
}

class _CreateChallengeSheetState extends ConsumerState<_CreateChallengeSheet> {
  final _formKey = GlobalKey<FormState>();
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  String _type = 'WEEKLY';
  String _metric = 'total_workouts';
  String? _muscleGroup;
  int? _exerciseId;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _submitting) return;
    if (_metric == 'max_weight' && _exerciseId == null) {
      setState(() => _error = 'Selecciona un ejercicio objetivo para el reto de peso máximo.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(gamificationRepositoryProvider).createChallenge(
            title: _titleCtrl.text.trim(),
            description: _descCtrl.text.trim(),
            type: _type,
            targetMetric: _metric,
            targetExerciseId: _metric == 'max_weight' ? _exerciseId : null,
            targetMuscleGroup: _metric != 'max_weight' ? _muscleGroup : null,
          );
      if (!mounted) return;
      ref.invalidate(challengesProvider);
      AppTheme.celebrate();
      Navigator.of(context, rootNavigator: true).pop();
      messenger.showSnackBar(
        const SnackBar(content: Text('Desafío creado · ¡Invita a tus amigos!')),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = apiErrorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final exercisesAsync = ref.watch(allExercisesProvider);
    final exercises = exercisesAsync.valueOrNull ?? const [];

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Nuevo desafío entre amigos', style: AppTheme.display(28)),
            const SizedBox(height: 6),
            const Text(
              'Reta a tus amigos por entrenamientos, volumen o peso máximo.',
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.error.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.error.withValues(alpha: 0.5)),
                ),
                child: Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12)),
              ),
            ],
            const SizedBox(height: 14),
            TextFormField(
              controller: _titleCtrl,
              maxLength: 255,
              decoration: const InputDecoration(
                labelText: 'Título del desafío',
                hintText: 'Ej.: Reto de volumen en pecho',
                counterText: '',
              ),
              validator: (v) => v == null || v.trim().isEmpty ? 'Escribe un título' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _descCtrl,
              maxLines: 2,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'Descripción',
                hintText: 'Describe las reglas o meta del reto',
                counterText: '',
              ),
              validator: (v) => v == null || v.trim().isEmpty ? 'Escribe una descripción' : null,
            ),
            const SizedBox(height: 14),
            const Text('DURACIÓN', style: AppTheme.label),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Semanal'),
                  selected: _type == 'WEEKLY',
                  onSelected: (_) => setState(() => _type = 'WEEKLY'),
                ),
                ChoiceChip(
                  label: const Text('Mensual'),
                  selected: _type == 'MONTHLY',
                  onSelected: (_) => setState(() => _type = 'MONTHLY'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Text('MÉTRICA', style: AppTheme.label),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Entrenamientos'),
                  selected: _metric == 'total_workouts',
                  onSelected: (_) => setState(() => _metric = 'total_workouts'),
                ),
                ChoiceChip(
                  label: const Text('Volumen total'),
                  selected: _metric == 'total_volume',
                  onSelected: (_) => setState(() => _metric = 'total_volume'),
                ),
                ChoiceChip(
                  label: const Text('Peso máximo'),
                  selected: _metric == 'max_weight',
                  onSelected: (_) => setState(() => _metric = 'max_weight'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_metric == 'max_weight') ...[
              if (exercisesAsync.isLoading && exercises.isEmpty)
                Semantics(
                  label: 'Cargando catálogo de ejercicios',
                  child: const ShimmerBox(height: 54, radius: 16),
                )
              else if (exercisesAsync.hasError && exercises.isEmpty)
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'No se pudieron cargar los ejercicios.',
                        style: TextStyle(color: AppTheme.error, fontSize: 12),
                      ),
                    ),
                    TextButton(
                      onPressed: () => ref.invalidate(allExercisesProvider),
                      child: const Text('Reintentar'),
                    ),
                  ],
                )
              else
                DropdownButtonFormField<int>(
                  initialValue: exercises.any((e) => e.id == _exerciseId) ? _exerciseId : null,
                  decoration: const InputDecoration(labelText: 'Ejercicio objetivo'),
                  isExpanded: true,
                  items: [
                    for (final ex in exercises)
                      DropdownMenuItem(
                        value: ex.id,
                        child: Text(ex.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setState(() {
                    _exerciseId = v;
                    _error = null;
                  }),
                ),
            ] else
              DropdownButtonFormField<String?>(
                initialValue: _muscleGroup,
                decoration: const InputDecoration(labelText: 'Grupo muscular (opcional)'),
                isExpanded: true,
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Cualquier músculo')),
                  for (final entry in muscleNames.entries)
                    DropdownMenuItem<String?>(value: entry.key, child: Text(entry.value)),
                ],
                onChanged: (v) => setState(() => _muscleGroup = v),
              ),
            const SizedBox(height: 18),
            GradientButton(
              label: 'Crear desafío',
              icon: Icons.flag_rounded,
              loading: _submitting,
              onPressed: _submitting ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }
}
