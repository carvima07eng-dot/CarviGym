import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../config/ranks.dart';
import '../../config/spanish_labels.dart';
import '../../config/theme.dart';
import '../../models/coaching.dart';
import '../../models/program.dart';
import '../../models/recovery.dart';
import '../../models/routine.dart';
import '../../models/stats.dart';
import '../../models/workout.dart';
import '../../providers/auth_provider.dart';
import '../../providers/chat_provider.dart';
import '../../providers/coaching_provider.dart';
import '../../providers/organization_provider.dart';
import '../../providers/program_provider.dart';
import '../../providers/routine_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/coaching_repository.dart';
import '../../repositories/organization_repository.dart';
import '../../widgets/club/member_pass_sheet.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/ui/ui.dart';

/// Personal Trainer 360° Client Dossier screen.
class ClientDossierScreen extends ConsumerStatefulWidget {
  final int orgId;
  final int userId;
  const ClientDossierScreen({super.key, required this.orgId, required this.userId});

  @override
  ConsumerState<ClientDossierScreen> createState() => _ClientDossierScreenState();
}

class _ClientDossierScreenState extends ConsumerState<ClientDossierScreen> {
  String _noteFilter = 'ALL'; // ALL | PINNED | SHARED | PRIVATE
  bool _busy = false;

  ClientDossierParams get _params => (orgId: widget.orgId, clientUserId: widget.userId);

  void _refresh() {
    ref.invalidate(clientDossierProvider(_params));
    ref.invalidate(coachingNotesProvider((orgId: widget.orgId, clientUserId: widget.userId)));
    ref.invalidate(coachingRosterProvider);
    ref.invalidate(coachingAnalyticsProvider(widget.orgId));
    ref.invalidate(b2bDashboardProvider(widget.orgId));
    ref.invalidate(myCoachingPlanProvider(widget.orgId));
  }

  Future<void> _openEditGoalsSheet(ClientDossier dossier) async {
    final updated = await showModalBottomSheet<ClientDossier>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _EditClientGoalsSheet(orgId: widget.orgId, dossier: dossier),
    );
    if (updated == null || !mounted) return;
    _refresh();
    AppTheme.celebrate();
    showBrandedSnackBar(
      context,
      'Metas y macros sincronizados con el Wellness de ${dossier.name}',
      backgroundColor: AppTheme.success,
    );
  }

  Future<void> _openSendNudgeSheet(ClientDossier dossier) async {
    final sent = await showModalBottomSheet<CoachingNudge>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _SendNudgeSheet(orgId: widget.orgId, dossier: dossier),
    );
    if (sent == null || !mounted) return;
    _refresh();
    AppTheme.celebrate();
    showBrandedSnackBar(
      context,
      'Aviso enviado a ${dossier.name}',
      backgroundColor: AppTheme.success,
    );
  }

  Future<void> _openAssignRoutineSheet(ClientDossier dossier) async {
    final assigned = await showModalBottomSheet<Routine>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _DossierAssignRoutineSheet(orgId: widget.orgId, dossier: dossier),
    );
    if (assigned == null || !mounted) return;
    _refresh();
    AppTheme.celebrate();
    showBrandedSnackBar(
      context,
      'Rutina "${assigned.name}" asignada a ${dossier.name}',
      backgroundColor: AppTheme.success,
    );
  }

  Future<void> _openAssignProgramSheet(ClientDossier dossier, BrandTheme brand) async {
    final outcome = await showModalBottomSheet<({TrainingProgram? program, PlanUpgradeInfo? upgradeRequired})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => Theme(
        data: AppTheme.buildDarkTheme(brand: brand),
        child: _AssignProgramSheet(
          orgId: widget.orgId,
          clientUserId: dossier.userId,
          clientName: dossier.name,
          initialGoal: dossier.fitnessGoal,
          initialDaysPerWeek: dossier.targetWorkoutsPerWeek,
        ),
      ),
    );
    if (outcome == null || !mounted) return;
    if (outcome.upgradeRequired != null) {
      await showPlanUpgradeDialog(
        context,
        outcome.upgradeRequired!,
        onUpgradeTap: () => GoRouter.maybeOf(context)?.go('/club/${widget.orgId}/b2b'),
      );
      return;
    }
    if (outcome.program != null) {
      _refresh();
      ref.invalidate(conversationsProvider);
      if (dossier.userId == ref.read(currentUserIdProvider)) {
        ref.invalidate(activeProgramProvider);
        ref.invalidate(programsProvider);
        ref.invalidate(myRoutinesProvider);
      }
      AppTheme.celebrate();
      showBrandedSnackBar(
        context,
        'Mesociclo IA asignado y enviado por chat',
        backgroundColor: AppTheme.success,
      );
    }
  }

  Future<void> _openNoteSheet(ClientDossier dossier, {CoachingNote? existing}) async {
    final saved = await showModalBottomSheet<CoachingNote>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _CoachingNoteSheet(
        orgId: widget.orgId,
        clientUserId: dossier.userId,
        clientName: dossier.name,
        existing: existing,
      ),
    );
    if (saved == null || !mounted) return;
    _refresh();
    AppTheme.impact();
    showBrandedSnackBar(
      context,
      existing == null ? 'Nota de coaching guardada' : 'Nota actualizada',
      backgroundColor: AppTheme.success,
    );
  }

  Future<void> _togglePinNote(CoachingNote note) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(coachingRepositoryProvider).updateNote(
            widget.orgId,
            note.id,
            pinned: !note.pinned,
          );
      _refresh();
      if (!mounted) return;
      AppTheme.tap();
      showBrandedSnackBar(context, note.pinned ? 'Nota desfijada' : 'Nota fijada en portada');
    } catch (e) {
      if (!mounted) return;
      showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteNote(CoachingNote note) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Eliminar nota?'),
        content: const Text('Esta nota dejará de aparecer en el dossier del cliente.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.error,
              foregroundColor: pickOnColor(AppTheme.error),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(coachingRepositoryProvider).deleteNote(widget.orgId, note.id);
      _refresh();
      if (!mounted) return;
      showBrandedSnackBar(context, 'Nota eliminada');
    } catch (e) {
      if (!mounted) return;
      showBrandedSnackBar(context, apiErrorMessage(e), backgroundColor: AppTheme.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dossierAsync = ref.watch(clientDossierProvider(_params));
    final org = ref.watch(organizationDetailProvider(widget.orgId)).valueOrNull?.organization;
    final brand = org != null ? brandThemeFromOrganization(org) : BrandTheme.of(context);
    final scopedTheme = org != null ? AppTheme.buildDarkTheme(brand: brand) : Theme.of(context);

    return Theme(
      data: scopedTheme,
      child: Scaffold(
        appBar: AppBar(
          leading: Navigator.canPop(context)
              ? null
              : IconButton(
                  tooltip: 'Volver al Panel B2B',
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: () => GoRouter.maybeOf(context)?.go('/club/${widget.orgId}/b2b'),
                ),
          title: const FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              'Dossier 360° del Cliente',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          actions: [
            IconButton(
              tooltip: 'Actualizar dossier',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _refresh,
            ),
          ],
        ),
        body: dossierAsync.when(
          loading: () => const ListCardsSkeleton(count: 5, height: 96),
          error: (e, _) {
            final upgrade = parsePlanUpgradeError(e);
            if (upgrade != null) {
              return PlanUpgradeGateCard(
                info: upgrade,
                title: 'Dossier 360° de Entrenadores',
                onUpgradeTap: () => GoRouter.maybeOf(context)?.go('/club/${widget.orgId}/b2b'),
              );
            }
            return ErrorState(
              apiErrorMessage(e),
              onRetry: _refresh,
            );
          },
          data: (d) => _buildBody(d, brand, isAdmin: org?.isAdmin ?? false),
        ),
      ),
    );
  }

  Widget _buildBody(ClientDossier d, BrandTheme brand, {required bool isAdmin}) {
    final isWide = MediaQuery.sizeOf(context).width >= 960;
    final myUid = ref.watch(currentUserIdProvider);

    final headerCard = _buildHeaderCard(d, brand, isSelf: myUid != null && myUid == d.userId);
    final telemetryStrip = _buildTelemetryStrip(d, brand);
    final goalsCard = _buildGoalsCard(d, brand);
    final routinesSection = _buildAssignedRoutinesSection(d, brand);
    final recoverySection = _buildRecoveryAndWellnessSection(d, brand);
    final notesSection = _buildNotesSection(d, brand, isAdmin: isAdmin, myUid: myUid);
    final nudgesSection = _buildNudgesSection(d, brand);
    final activitySection = _buildWorkoutsAndPrsSection(d, brand);

    return RefreshIndicator(
      color: brand.primary,
      backgroundColor: AppTheme.card,
      onRefresh: () async => _refresh(),
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 48),
        child: ResponsiveContainer.dashboard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              headerCard,
              telemetryStrip,
              const SizedBox(height: 14),
              if (isWide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 6,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          goalsCard,
                          routinesSection,
                          recoverySection,
                          activitySection,
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      flex: 5,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          notesSection,
                          nudgesSection,
                        ],
                      ),
                    ),
                  ],
                )
              else ...[
                goalsCard,
                routinesSection,
                recoverySection,
                notesSection,
                nudgesSection,
                activitySection,
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderCard(ClientDossier d, BrandTheme brand, {required bool isSelf}) {
    final statusLabel = SpanishLabels.membershipStatusLabel(d.membershipStatus);
    final statusColor = SpanishLabels.membershipStatusColor(d.membershipStatus);

    return AppCard(
      gradient: brand.heroGradient,
      glow: brand.primary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AvatarWidget(imageUrl: d.profileImageUrl, name: d.name, radius: 28),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '@${d.username} · $statusLabel${d.department != null && d.department!.isNotEmpty ? ' · ${d.department}' : ''}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: statusColor, fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                    if (d.assignedCoachName != null && d.assignedCoachName!.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        'Entrenador: ${d.assignedCoachName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: brand.secondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (d.fitnessGoal != null || d.experienceLevel != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (d.fitnessGoal != null && d.fitnessGoal!.isNotEmpty)
                  _DossierPill(label: _fitnessGoalEs(d.fitnessGoal!), color: brand.primary),
                if (d.experienceLevel != null && d.experienceLevel!.isNotEmpty)
                  _DossierPill(label: _experienceLevelEs(d.experienceLevel!), color: brand.secondary),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!isSelf) ...[
                ElevatedButton.icon(
                  onPressed: () => context.push('/chat/${d.userId}'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: brand.primary,
                    foregroundColor: brand.onPrimary,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  ),
                  icon: const Icon(Icons.chat_rounded, size: 17),
                  label: const Text('Chat directo', style: TextStyle(fontSize: 12.5)),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _openSendNudgeSheet(d),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                  icon: Icon(Icons.notifications_active_rounded, size: 16, color: brand.secondary),
                  label: const Text('Enviar Nudge', style: TextStyle(fontSize: 12.5)),
                ),
              ],
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _openAssignRoutineSheet(d),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
                icon: Icon(Icons.assignment_add, size: 16, color: brand.primary),
                label: const Text('Asignar rutina', style: TextStyle(fontSize: 12.5)),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _openAssignProgramSheet(d, brand),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  side: BorderSide(color: brand.secondary.withValues(alpha: 0.65)),
                ),
                icon: Icon(Icons.auto_awesome_rounded, size: 16, color: brand.secondary),
                label: const Text('Asignar Mesociclo IA', style: TextStyle(fontSize: 12.5)),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _openEditGoalsSheet(d),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
                icon: const Icon(Icons.tune_rounded, size: 16),
                label: const Text('Editar objetivos', style: TextStyle(fontSize: 12.5)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTelemetryStrip(ClientDossier d, BrandTheme brand) {
    final avgAdherence = d.assignedRoutines.isEmpty
        ? null
        : (d.assignedRoutines.fold<int>(0, (s, r) => s + r.weeklyAdherencePct) /
                d.assignedRoutines.length)
            .round();
    // Backend returns recentWellness7d ordered ASCENDING by logDate, so .last is the most recent day.
    final latestReadiness =
        (d.wellnessConsentGranted && d.recentWellness7d.isNotEmpty)
            ? d.recentWellness7d.last.readinessScore
            : null;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _KpiTile(
              label: 'ADHERENCIA',
              value: avgAdherence != null ? '$avgAdherence%' : '--',
              color: (avgAdherence ?? 100) >= 75 ? AppTheme.success : AppTheme.warning,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _KpiTile(
              label: 'RACHA',
              value: '${d.currentStreak ?? 0} d',
              color: AppTheme.fire,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _KpiTile(
              label: 'READINESS',
              value: latestReadiness != null ? '$latestReadiness' : '--',
              color: brand.secondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGoalsCard(ClientDossier d, BrandTheme brand) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            'Objetivos y Macros (Sync Wellness)',
            action: 'Editar',
            onAction: _busy ? null : () => _openEditGoalsSheet(d),
          ),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _MetricChip(
                      label: 'Meta semanal',
                      value: d.targetWorkoutsPerWeek != null
                          ? '${d.targetWorkoutsPerWeek} días/sem'
                          : 'Sin definir',
                    ),
                    _MetricChip(
                      label: 'Peso objetivo',
                      value: d.targetWeightKg != null
                          ? '${d.targetWeightKg!.toStringAsFixed(1)} kg'
                          : 'Sin definir',
                    ),
                    _MetricChip(
                      label: 'Calorías objetivo',
                      value: d.targetCalories != null ? '${d.targetCalories} kcal' : 'Sin definir',
                    ),
                    _MetricChip(
                      label: 'Proteína diaria',
                      value: d.targetProteinG != null ? '${d.targetProteinG} g' : 'Sin definir',
                    ),
                  ],
                ),
                if (d.bodyGoalSummary != null && d.bodyGoalSummary!.trim().isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    d.bodyGoalSummary!.trim(),
                    style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary, height: 1.35),
                  ),
                ],
                if (d.goalTargetDate != null && d.goalTargetDate!.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(Icons.flag_rounded, size: 15, color: brand.secondary),
                      const SizedBox(width: 6),
                      Text(
                        'Fecha objetivo: ${d.goalTargetDate}',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: brand.secondary),
                      ),
                    ],
                  ),
                ],
                if (d.lastCoachCheckinAt != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Último check-in coach: ${DateFormat('dd/MM/yyyy HH:mm').format(d.lastCoachCheckinAt!)}',
                    style: const TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
                  ),
                ],
              ],
            ),
          ),
        ],
      );

  Widget _buildAssignedRoutinesSection(ClientDossier d, BrandTheme brand) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            'Rutinas Asignadas y Adherencia',
            action: '+ Asignar',
            onAction: _busy ? null : () => _openAssignRoutineSheet(d),
          ),
          if (d.assignedRoutines.isEmpty)
            const AppCard(
              child: Text(
                'Todavía no tiene rutinas asignadas por el club.',
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
              ),
            )
          else
            for (final r in d.assignedRoutines)
              AppCard(
                onTap: () => context.push('/routines/${r.routine.id}'),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            r.routine.name,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${r.weeklyAdherencePct}%',
                          style: AppTheme.display(
                            24,
                            color: r.weeklyAdherencePct >= 80
                                ? AppTheme.success
                                : r.weeklyAdherencePct >= 50
                                    ? AppTheme.warning
                                    : AppTheme.error,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    AnimatedProgressBar(
                      value: (r.weeklyAdherencePct / 100.0).clamp(0.0, 1.0),
                      height: 7,
                      color: brand.primary,
                      trackColor: AppTheme.surface,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${r.completedThisWeek}/${r.targetDaysPerWeek} esta semana · ${r.completedLast30d} sesiones en 30d',
                      style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                    ),
                    if (r.routine.coachNote != null && r.routine.coachNote!.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Nota: ${r.routine.coachNote}',
                        style: TextStyle(fontSize: 12, color: brand.secondary),
                      ),
                    ],
                  ],
                ),
              ),
        ],
      );

  Widget _buildRecoveryAndWellnessSection(ClientDossier d, BrandTheme brand) {
    final Recovery? rec = d.recovery;
    final bio = rec?.biomechanics;
    final fatigued = rec?.muscles.where((m) => m.status == 'FATIGUED' || m.recovery < 55).toList() ??
        const <MuscleRecovery>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Recuperación, Biomecánica y Bienestar'),
        if (rec != null)
          AppCard(
            glow: (bio?.deloadRecommended == true || bio?.deloadShieldActive == true)
                ? AppTheme.warning
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ProgressRing(
                      value: (rec.overall / 100.0).clamp(0.0, 1.0),
                      size: 64,
                      stroke: 6,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('${rec.overall}%', style: AppTheme.display(18)),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('RECUPERACIÓN GLOBAL', style: AppTheme.label),
                          Text(
                            bio != null
                                ? 'Equilibrio biomecánico: ${bio.balanceScore}/100'
                                : 'Estado muscular actualizado',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                          ),
                          if (bio != null)
                            Text(
                              'Empuje/Tracción: ${bio.pushPullRatio.toStringAsFixed(2)} · Sup/Inf: ${bio.upperLowerRatio.toStringAsFixed(2)}',
                              style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (bio != null && (bio.deloadShieldActive || bio.deloadRecommended)) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.warning.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.warning),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.shield_rounded, size: 18, color: AppTheme.warning),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            bio.deloadShieldActive
                                ? 'Escudo de Descarga activo (${bio.deloadShieldUntil ?? 'en curso'}): reducir volumen e intensidad.'
                                : 'Descarga recomendada por carga acumulada (${bio.setsLast7Days} series en 7 días).',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.warning,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (bio != null && bio.alerts.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  for (final alert in bio.alerts)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.warning_amber_rounded, size: 16, color: AppTheme.fire),
                          const SizedBox(width: 6),
                          Expanded(child: Text(alert, style: const TextStyle(fontSize: 12.5))),
                        ],
                      ),
                    ),
                ],
                if (fatigued.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text('GRUPOS CON FATIGA ACTIVA', style: AppTheme.label),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final m in fatigued)
                        _DossierPill(
                          label: '${muscleName(m.muscleGroup)} (${m.recovery}%)',
                          color: m.recovery < 40 ? AppTheme.error : AppTheme.warning,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        AppCard(
          padding: const EdgeInsets.all(14),
          child: d.wellnessConsentGranted
              ? (d.recentWellness7d.isEmpty
                  ? const Text(
                      'Consentimiento Wellness activo, sin registros en los últimos 7 días.',
                      style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
                    )
                  : _buildWellness7dSummary(d, brand))
              : const Row(
                  children: [
                    Icon(Icons.privacy_tip_rounded, size: 18, color: AppTheme.textSecondary),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Privacidad RGPD: el cliente no ha habilitado el envío de telemetría de sueño/estrés.',
                        style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildWellness7dSummary(ClientDossier d, BrandTheme brand) {
    final days = d.recentWellness7d;
    final avgSleep = days.fold<double>(0, (s, w) => s + w.sleepHours) / days.length;
    final avgReady = days.fold<int>(0, (s, w) => s + w.readinessScore) / days.length;
    final avgStress = days.fold<int>(0, (s, w) => s + w.stressLevel) / days.length;
    final avgSteps = days.fold<int>(0, (s, w) => s + w.steps) / days.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('TELEMETRÍA WELLNESS (ÚLTIMOS 7 DÍAS)', style: AppTheme.label),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _MetricChip(label: 'Readiness medio', value: '${avgReady.toStringAsFixed(0)}/100'),
            _MetricChip(label: 'Sueño medio', value: '${avgSleep.toStringAsFixed(1)} h'),
            _MetricChip(label: 'Estrés medio', value: '${avgStress.toStringAsFixed(1)}/5'),
            _MetricChip(label: 'Pasos/día', value: avgSteps.toStringAsFixed(0)),
          ],
        ),
      ],
    );
  }

  Widget _buildNotesSection(
    ClientDossier d,
    BrandTheme brand, {
    required bool isAdmin,
    required int? myUid,
  }) {
    final filtered = d.notes.where((n) {
      return switch (_noteFilter) {
        'PINNED' => n.pinned,
        'SHARED' => n.isSharedWithClient,
        'PRIVATE' => !n.isSharedWithClient,
        _ => true,
      };
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Notas de Coaching (${d.notes.length})',
          action: '+ Nueva nota',
          onAction: _busy ? null : () => _openNoteSheet(d),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('Todas'),
                selected: _noteFilter == 'ALL',
                onSelected: (_) => setState(() => _noteFilter = 'ALL'),
              ),
              ChoiceChip(
                label: const Text('Fijadas'),
                selected: _noteFilter == 'PINNED',
                onSelected: (_) => setState(() => _noteFilter = 'PINNED'),
              ),
              ChoiceChip(
                label: const Text('Compartidas'),
                selected: _noteFilter == 'SHARED',
                onSelected: (_) => setState(() => _noteFilter = 'SHARED'),
              ),
              ChoiceChip(
                label: const Text('Solo equipo'),
                selected: _noteFilter == 'PRIVATE',
                onSelected: (_) => setState(() => _noteFilter = 'PRIVATE'),
              ),
            ],
          ),
        ),
        if (filtered.isEmpty)
          const AppCard(
            child: Text(
              'No hay notas en esta categoría. Añade una nota técnica, nutricional o de lesión.',
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
            ),
          )
        else
          for (final n in filtered)
            Builder(
              builder: (_) {
                final canModifyNote = isAdmin || (myUid != null && n.authorUserId == myUid);
                return AppCard(
                  glow: n.pinned ? AppTheme.warning : null,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (n.pinned)
                                  const Icon(Icons.push_pin_rounded, size: 15, color: AppTheme.warning),
                                _DossierPill(
                                  label: SpanishLabels.noteCategoryLabel(n.category),
                                  color: SpanishLabels.noteCategoryColor(n.category),
                                ),
                                Text(
                                  SpanishLabels.noteVisibilityLabel(n.visibility),
                                  style: const TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
                                ),
                              ],
                            ),
                          ),
                          if (canModifyNote) ...[
                            IconButton(
                              tooltip: n.pinned ? 'Desfijar' : 'Fijar nota',
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                              padding: EdgeInsets.zero,
                              onPressed: _busy ? null : () => _togglePinNote(n),
                              icon: Icon(
                                n.pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                                size: 18,
                                color: n.pinned ? AppTheme.warning : AppTheme.textSecondary,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Editar nota',
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                              padding: EdgeInsets.zero,
                              onPressed: _busy ? null : () => _openNoteSheet(d, existing: n),
                              icon: const Icon(Icons.edit_outlined, size: 18),
                            ),
                            IconButton(
                              tooltip: 'Eliminar nota',
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                              padding: EdgeInsets.zero,
                              onPressed: _busy ? null : () => _deleteNote(n),
                              icon: const Icon(Icons.delete_outline_rounded, size: 18, color: AppTheme.error),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(n.content, style: const TextStyle(fontSize: 13.5, height: 1.4)),
                      const SizedBox(height: 6),
                      Text(
                        'Por ${n.authorName}${n.createdAt != null ? ' · ${DateFormat('dd/MM HH:mm').format(n.createdAt!)}' : ''}',
                        style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                      ),
                    ],
                  ),
                );
              },
            ),
      ],
    );
  }

  Widget _buildNudgesSection(ClientDossier d, BrandTheme brand) {
    if (d.recentNudges.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Historial de Avisos (Nudges)'),
        for (final nudge in d.recentNudges.take(5))
          AppCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _DossierPill(
                      label: SpanishLabels.nudgeTypeLabel(nudge.nudgeType),
                      color: brand.secondary,
                    ),
                    const Spacer(),
                    if (nudge.createdAt != null)
                      Text(
                        DateFormat('dd/MM HH:mm').format(nudge.createdAt!),
                        style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(nudge.message, style: const TextStyle(fontSize: 13)),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildWorkoutsAndPrsSection(ClientDossier d, BrandTheme brand) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (d.personalRecords.isNotEmpty) ...[
            const SectionHeader('Récords Personales y PRs Verificados'),
            AppCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  for (final PersonalRecord pr in d.personalRecords.take(6))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Icon(
                            pr.verified ? Icons.verified_rounded : Icons.emoji_events_rounded,
                            size: 20,
                            color: pr.verified ? AppTheme.success : AppTheme.warning,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  pr.exerciseName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                ),
                                Text(
                                  '${muscleName(pr.muscleGroup)} · ${pr.maxWeight.toStringAsFixed(1)} kg × ${pr.maxReps}'
                                  '${pr.verified && pr.bestFormScore != null ? ' · Spotter ${pr.bestFormScore}%' : ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '${pr.best1RM.toStringAsFixed(0)} kg',
                                style: AppTheme.display(18, color: brand.primary),
                              ),
                              const Text('1RM est.', style: TextStyle(fontSize: 10, color: AppTheme.textMuted)),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (d.recentWorkouts.isNotEmpty) ...[
            const SectionHeader('Entrenamientos Recientes'),
            AppCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  for (final WorkoutSummary w in d.recentWorkouts.take(6))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Icon(Icons.fitness_center_rounded, size: 18, color: brand.secondary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  w.routineName?.isNotEmpty == true
                                      ? w.routineName!
                                      : 'Sesión #${w.id}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                ),
                                Text(
                                  '${w.exerciseCount} ejercicios · ${w.totalSets} series'
                                  '${w.durationMinutes != null ? ' · ${w.durationMinutes} min' : ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            w.totalVolume >= 1000
                                ? '${(w.totalVolume / 1000).toStringAsFixed(1)} t'
                                : '${w.totalVolume.toStringAsFixed(0)} kg',
                            style: AppTheme.display(17, color: AppTheme.success),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      );

  static String _fitnessGoalEs(String raw) => switch (raw.toUpperCase()) {
        'HYPERTROPHY' || 'GAIN_MUSCLE' => 'Hipertrofia',
        'STRENGTH' => 'Fuerza',
        'FAT_LOSS' || 'LOSE_WEIGHT' => 'Pérdida de grasa',
        'ENDURANCE' => 'Resistencia',
        'RECOMP' || 'BODY_RECOMPOSITION' => 'Recomposición',
        'GENERAL_FITNESS' || 'MAINTAIN' => 'Salud general',
        _ => raw,
      };

  static String _experienceLevelEs(String raw) => switch (raw.toUpperCase()) {
        'BEGINNER' => 'Principiante',
        'INTERMEDIATE' => 'Intermedio',
        'ADVANCED' => 'Avanzado',
        'ELITE' => 'Élite',
        _ => raw,
      };
}

class _KpiTile extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _KpiTile({required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppTheme.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.label.copyWith(fontSize: 9.5),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, maxLines: 1, style: AppTheme.display(24, color: color)),
            ),
          ],
        ),
      );
}

class _MetricChip extends StatelessWidget {
  final String label;
  final String value;
  const _MetricChip({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
            const SizedBox(height: 2),
            Text(value, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
          ],
        ),
      );
}

class _DossierPill extends StatelessWidget {
  final String label;
  final Color color;
  const _DossierPill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Text(
          label,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
        ),
      );
}

// ------------------------------------------------------------------ STATEFUL MODALS

class _EditClientGoalsSheet extends ConsumerStatefulWidget {
  final int orgId;
  final ClientDossier dossier;
  const _EditClientGoalsSheet({required this.orgId, required this.dossier});

  @override
  ConsumerState<_EditClientGoalsSheet> createState() => _EditClientGoalsSheetState();
}

class _EditClientGoalsSheetState extends ConsumerState<_EditClientGoalsSheet> {
  late final TextEditingController _daysCtrl;
  late final TextEditingController _weightCtrl;
  late final TextEditingController _calCtrl;
  late final TextEditingController _protCtrl;
  late final TextEditingController _summaryCtrl;
  String? _targetDate;
  bool _submitting = false;
  String? _daysError;
  String? _weightError;
  String? _calError;
  String? _protError;
  String? _error;

  @override
  void initState() {
    super.initState();
    final d = widget.dossier;
    _daysCtrl = TextEditingController(text: '${d.targetWorkoutsPerWeek ?? 4}');
    _weightCtrl = TextEditingController(
      text: d.targetWeightKg != null ? d.targetWeightKg!.toStringAsFixed(1) : '',
    );
    _calCtrl = TextEditingController(
      text: d.targetCalories != null ? '${d.targetCalories}' : '',
    );
    _protCtrl = TextEditingController(
      text: d.targetProteinG != null ? '${d.targetProteinG}' : '',
    );
    _summaryCtrl = TextEditingController(text: d.bodyGoalSummary ?? '');
    _targetDate = d.goalTargetDate;
  }

  @override
  void dispose() {
    _daysCtrl.dispose();
    _weightCtrl.dispose();
    _calCtrl.dispose();
    _protCtrl.dispose();
    _summaryCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final initial = (_targetDate != null ? DateTime.tryParse(_targetDate!) : null) ??
        now.add(const Duration(days: 60));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(now) ? now : initial,
      firstDate: now,
      lastDate: now.add(const Duration(days: 730)),
    );
    if (picked != null && mounted) {
      setState(() => _targetDate = DateFormat('yyyy-MM-dd').format(picked));
    }
  }

  Future<void> _submit() async {
    final days = int.tryParse(_daysCtrl.text.trim());
    final rawWeight = _weightCtrl.text.trim().replaceAll(',', '.');
    final weight = rawWeight.isEmpty ? null : double.tryParse(rawWeight);
    final rawCal = _calCtrl.text.trim();
    final cal = rawCal.isEmpty ? null : int.tryParse(rawCal);
    final rawProt = _protCtrl.text.trim();
    final prot = rawProt.isEmpty ? null : int.tryParse(rawProt);

    setState(() {
      _daysError = (days == null || days < 1 || days > 7) ? 'Entre 1 y 7 días' : null;
      _weightError = (rawWeight.isNotEmpty && (weight == null || weight < 35 || weight > 250))
          ? 'Entre 35 y 250 kg'
          : null;
      _calError = (rawCal.isNotEmpty && (cal == null || cal < 1000 || cal > 8000))
          ? 'Entre 1000 y 8000'
          : null;
      _protError = (rawProt.isNotEmpty && (prot == null || prot < 40 || prot > 400))
          ? 'Entre 40 y 400 g'
          : null;
      _error = null;
    });
    if (_daysError != null || _weightError != null || _calError != null || _protError != null) {
      return;
    }

    setState(() => _submitting = true);

    try {
      final updated = await ref.read(coachingRepositoryProvider).updateClientGoals(
            widget.orgId,
            widget.dossier.userId,
            targetWorkoutsPerWeek: days,
            targetWeightKg: weight,
            targetCalories: cal,
            targetProteinG: prot,
            bodyGoalSummary: _summaryCtrl.text.trim(),
            goalTargetDate: _targetDate,
          );
      if (!mounted) return;
      Navigator.of(context).pop(updated);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(e);
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.of(context).viewInsets.bottom + 20),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Objetivos y Macros · ${widget.dossier.name}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Los macros se sincronizan automáticamente con la pantalla de Bienestar del cliente.',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _daysCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) {
                          if (_daysError != null) setState(() => _daysError = null);
                        },
                        decoration: InputDecoration(labelText: 'Días/semana', errorText: _daysError),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _weightCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) {
                          if (_weightError != null) setState(() => _weightError = null);
                        },
                        decoration: InputDecoration(labelText: 'Peso obj. (kg)', errorText: _weightError),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _calCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) {
                          if (_calError != null) setState(() => _calError = null);
                        },
                        decoration: InputDecoration(labelText: 'Calorías (kcal)', errorText: _calError),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _protCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) {
                          if (_protError != null) setState(() => _protError = null);
                        },
                        decoration: InputDecoration(labelText: 'Proteína (g)', errorText: _protError),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _summaryCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Resumen del objetivo',
                    hintText: 'Ej: Recomposición corporal + técnica de sentadilla >90%',
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _pickDate,
                  icon: const Icon(Icons.calendar_month_rounded, size: 18),
                  label: Text(
                    _targetDate != null && _targetDate!.isNotEmpty
                        ? 'Fecha objetivo: $_targetDate'
                        : 'Seleccionar fecha objetivo (opcional)',
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
                ],
                const SizedBox(height: 14),
                GradientButton(
                  label: 'Guardar y sincronizar Wellness',
                  icon: Icons.sync_rounded,
                  loading: _submitting,
                  onPressed: _submitting ? null : _submit,
                ),
              ],
            ),
          ),
        ),
      );
}

class _SendNudgeSheet extends ConsumerStatefulWidget {
  final int orgId;
  final ClientDossier dossier;
  const _SendNudgeSheet({required this.orgId, required this.dossier});

  @override
  ConsumerState<_SendNudgeSheet> createState() => _SendNudgeSheetState();
}

class _SendNudgeSheetState extends ConsumerState<_SendNudgeSheet> {
  final _msgCtrl = TextEditingController();
  String _type = 'CHECKIN';
  bool _submitting = false;
  String? _error;

  static const _types = ['CHECKIN', 'PRAISE', 'RETENTION', 'TECHNIQUE', 'GOAL_REVIEW'];

  @override
  void initState() {
    super.initState();
    _msgCtrl.text = '¡Hola ${widget.dossier.name}! ¿Cómo te sientes esta semana con el plan?';
  }

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final msg = _msgCtrl.text.trim();
    if (msg.length < 3) {
      setState(() => _error = 'Escribe un mensaje de al menos 3 caracteres');
      return;
    }
    setState(() {
      _error = null;
      _submitting = true;
    });
    try {
      final nudge = await ref.read(coachingRepositoryProvider).sendNudge(
            widget.orgId,
            widget.dossier.userId,
            nudgeType: _type,
            message: msg,
          );
      if (!mounted) return;
      Navigator.of(context).pop(nudge);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(e);
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.of(context).viewInsets.bottom + 20),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Enviar Nudge a ${widget.dossier.name}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final t in _types)
                      ChoiceChip(
                        label: Text(SpanishLabels.nudgeTypeLabel(t)),
                        selected: _type == t,
                        onSelected: (_) => setState(() => _type = t),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _msgCtrl,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: 'Mensaje directo al cliente',
                    errorText: _error,
                  ),
                ),
                const SizedBox(height: 14),
                GradientButton(
                  label: 'Enviar aviso ahora',
                  icon: Icons.send_rounded,
                  loading: _submitting,
                  onPressed: _submitting ? null : _submit,
                ),
              ],
            ),
          ),
        ),
      );
}

class _CoachingNoteSheet extends ConsumerStatefulWidget {
  final int orgId;
  final int clientUserId;
  final String clientName;
  final CoachingNote? existing;

  const _CoachingNoteSheet({
    required this.orgId,
    required this.clientUserId,
    required this.clientName,
    this.existing,
  });

  @override
  ConsumerState<_CoachingNoteSheet> createState() => _CoachingNoteSheetState();
}

class _CoachingNoteSheetState extends ConsumerState<_CoachingNoteSheet> {
  late final TextEditingController _contentCtrl;
  late String _category;
  late String _visibility;
  late bool _pinned;
  bool _submitting = false;
  String? _error;

  static const _categories = ['GENERAL', 'TECHNIQUE', 'NUTRITION', 'INJURY', 'CHECKIN', 'GOAL'];

  @override
  void initState() {
    super.initState();
    _contentCtrl = TextEditingController(text: widget.existing?.content ?? '');
    _category = widget.existing?.category ?? 'GENERAL';
    _visibility = widget.existing?.visibility ?? 'STAFF_ONLY';
    _pinned = widget.existing?.pinned ?? false;
  }

  @override
  void dispose() {
    _contentCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _contentCtrl.text.trim();
    if (text.length < 2) {
      setState(() => _error = 'Escribe una nota de al menos 2 caracteres');
      return;
    }
    setState(() {
      _error = null;
      _submitting = true;
    });
    try {
      final repo = ref.read(coachingRepositoryProvider);
      final saved = widget.existing == null
          ? await repo.createNote(
              widget.orgId,
              clientUserId: widget.clientUserId,
              category: _category,
              visibility: _visibility,
              content: text,
              pinned: _pinned,
            )
          : await repo.updateNote(
              widget.orgId,
              widget.existing!.id,
              category: _category,
              visibility: _visibility,
              content: text,
              pinned: _pinned,
            );
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(e);
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.of(context).viewInsets.bottom + 20),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.existing == null
                      ? 'Nueva nota · ${widget.clientName}'
                      : 'Editar nota · ${widget.clientName}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final c in _categories)
                      ChoiceChip(
                        label: Text(SpanishLabels.noteCategoryLabel(c)),
                        selected: _category == c,
                        onSelected: (_) => setState(() => _category = c),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Solo equipo'),
                      selected: _visibility == 'STAFF_ONLY',
                      onSelected: (_) => setState(() => _visibility = 'STAFF_ONLY'),
                    ),
                    ChoiceChip(
                      label: const Text('Compartida con cliente'),
                      selected: _visibility == 'SHARED_WITH_CLIENT',
                      onSelected: (_) => setState(() => _visibility = 'SHARED_WITH_CLIENT'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _contentCtrl,
                  maxLines: 4,
                  decoration: InputDecoration(
                    labelText: 'Contenido de la nota',
                    hintText: 'Observaciones técnicas, ajustes de carga, molestias o nutrición...',
                    errorText: _error,
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _pinned,
                  onChanged: (v) => setState(() => _pinned = v),
                  title: const Text('Fijar arriba en el dossier'),
                ),
                const SizedBox(height: 10),
                GradientButton(
                  label: widget.existing == null ? 'Guardar nota' : 'Actualizar nota',
                  icon: Icons.save_rounded,
                  loading: _submitting,
                  onPressed: _submitting ? null : _submit,
                ),
              ],
            ),
          ),
        ),
      );
}

class _DossierAssignRoutineSheet extends ConsumerStatefulWidget {
  final int orgId;
  final ClientDossier dossier;
  const _DossierAssignRoutineSheet({required this.orgId, required this.dossier});

  @override
  ConsumerState<_DossierAssignRoutineSheet> createState() => _DossierAssignRoutineSheetState();
}

class _DossierAssignRoutineSheetState extends ConsumerState<_DossierAssignRoutineSheet> {
  final _noteCtrl = TextEditingController(text: 'Prioriza técnica verificada >85% con Spotter IA');
  int _targetDays = 4;
  bool _notifyViaChat = true;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _assign(Routine r) async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final assigned = await ref.read(organizationRepositoryProvider).assignRoutine(
            widget.orgId,
            widget.dossier.userId,
            r.id,
            coachNote: _noteCtrl.text.trim(),
            targetDaysPerWeek: _targetDays,
            notifyViaChat: _notifyViaChat,
          );
      if (!mounted) return;
      Navigator.of(context).pop(assigned);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(e);
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final templatesAsync = ref.watch(coachingTemplatesProvider(widget.orgId));
    final templates = templatesAsync.valueOrNull ?? const <Routine>[];
    final personalAsync = ref.watch(myRoutinesProvider);
    final personal = personalAsync.valueOrNull ?? const <Routine>[];
    final isLoading = templatesAsync.isLoading || personalAsync.isLoading;
    final seenIds = <int>{};
    final combined = <Routine>[
      for (final r in templates)
        if (seenIds.add(r.id)) r,
      for (final r in personal)
        if (seenIds.add(r.id)) r,
    ];

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Asignar rutina a ${widget.dossier.name}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _noteCtrl,
                decoration: const InputDecoration(labelText: 'Nota del entrenador'),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Meta semanal:', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  for (final d in const [2, 3, 4, 5, 6])
                    ChoiceChip(
                      label: Text('${d}d'),
                      selected: _targetDays == d,
                      onSelected: (_) => setState(() => _targetDays = d),
                    ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _notifyViaChat,
                onChanged: (v) => setState(() => _notifyViaChat = v),
                title: const Text('Notificar por chat directo', style: TextStyle(fontSize: 13)),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
                ),
              if (combined.isEmpty && isLoading)
                const ListCardsSkeleton(
                  count: 3,
                  height: 64,
                  padding: EdgeInsets.symmetric(vertical: 8),
                )
              else if (combined.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                    'Aún no hay plantillas del club ni rutinas personales creadas.',
                    style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: combined.length,
                    itemBuilder: (_, i) {
                      final r = combined[i];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          r.isClubTemplate ? Icons.workspace_premium_rounded : Icons.list_alt_rounded,
                          color: r.isClubTemplate ? AppTheme.warning : AppTheme.accent,
                        ),
                        title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          '${r.exercises.length} ejercicios${r.isClubTemplate ? ' · Plantilla del club' : ''}',
                        ),
                        trailing: ElevatedButton(
                          onPressed: _submitting ? null : () => _assign(r),
                          child: const Text('Asignar'),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AssignProgramSheet extends ConsumerStatefulWidget {
  final int orgId;
  final int clientUserId;
  final String clientName;
  final String? initialGoal;
  final int? initialDaysPerWeek;

  const _AssignProgramSheet({
    required this.orgId,
    required this.clientUserId,
    required this.clientName,
    this.initialGoal,
    this.initialDaysPerWeek,
  });

  @override
  ConsumerState<_AssignProgramSheet> createState() => _AssignProgramSheetState();
}

class _AssignProgramSheetState extends ConsumerState<_AssignProgramSheet> {
  final _nameCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  late String _goal;
  int _durationWeeks = 6;
  late int _daysPerWeek;
  bool _includeDeload = true;
  bool _submitting = false;
  String? _nameError;
  String? _noteError;
  String? _error;

  static const _goals = [
    ('HYPERTROPHY', 'Hipertrofia'),
    ('STRENGTH', 'Fuerza'),
    ('FAT_LOSS', 'Definición'),
    ('ATHLETIC', 'Atlético'),
    ('POWERBUILDING', 'Powerbuilding'),
  ];
  static const _durations = [4, 6, 8, 12];
  static const _daysOptions = [3, 4, 5, 6];

  @override
  void initState() {
    super.initState();
    final rawGoal = widget.initialGoal?.trim().toUpperCase();
    _goal = switch (rawGoal) {
      'STRENGTH' => 'STRENGTH',
      'FAT_LOSS' || 'LOSE_WEIGHT' => 'FAT_LOSS',
      'ATHLETIC' || 'ENDURANCE' => 'ATHLETIC',
      'POWERBUILDING' => 'POWERBUILDING',
      _ => 'HYPERTROPHY',
    };
    final d = widget.initialDaysPerWeek ?? 4;
    _daysPerWeek = d.clamp(3, 6);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final name = _nameCtrl.text.trim();
    final note = _noteCtrl.text.trim();
    setState(() {
      _nameError = name.length > 120 ? 'Máximo 120 caracteres' : null;
      _noteError = note.length > 300 ? 'Máximo 300 caracteres' : null;
      _error = null;
    });
    if (_nameError != null || _noteError != null) return;

    setState(() => _submitting = true);
    try {
      final program = await ref.read(coachingRepositoryProvider).assignProgram(
            widget.orgId,
            widget.clientUserId,
            goal: _goal,
            name: name.isEmpty ? null : name,
            durationWeeks: _durationWeeks,
            daysPerWeek: _daysPerWeek,
            includeDeloadWeek: _includeDeload,
            coachNote: note.isEmpty ? null : note,
          );
      if (!mounted) return;
      Navigator.of(context).pop((program: program, upgradeRequired: null));
    } catch (e) {
      if (!mounted) return;
      final upgrade = parsePlanUpgradeError(e);
      if (upgrade != null) {
        Navigator.of(context).pop((program: null, upgradeRequired: upgrade));
      } else {
        setState(() {
          _error = apiErrorMessage(e);
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Asignar Mesociclo IA · ${widget.clientName}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              const Text(
                'Genera un mesociclo periodizado personalizado y notifícalo automáticamente por chat directo.',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                onChanged: (_) {
                  if (_nameError != null) setState(() => _nameError = null);
                },
                decoration: InputDecoration(
                  labelText: 'Nombre del mesociclo (opcional)',
                  hintText: 'Ej: Hipertrofia 6 Semanas Pro',
                  errorText: _nameError,
                ),
              ),
              const SizedBox(height: 12),
              const Text('Objetivo principal', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final g in _goals)
                    ChoiceChip(
                      label: Text(g.$2),
                      selected: _goal == g.$1,
                      onSelected: (_) => setState(() => _goal = g.$1),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const Text('Duración del mesociclo', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final w in _durations)
                    ChoiceChip(
                      label: Text('$w semanas'),
                      selected: _durationWeeks == w,
                      onSelected: (_) => setState(() => _durationWeeks = w),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const Text('Frecuencia semanal', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final d in _daysOptions)
                    ChoiceChip(
                      label: Text('$d días/sem'),
                      selected: _daysPerWeek == d,
                      onSelected: (_) => setState(() => _daysPerWeek = d),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _includeDeload,
                onChanged: (v) => setState(() => _includeDeload = v),
                title: const Text('Incluir semana de descarga (Deload)', style: TextStyle(fontSize: 13)),
                subtitle: const Text(
                  'Reduce volumen y fatiga acumulada al cierre del bloque.',
                  style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _noteCtrl,
                maxLines: 2,
                onChanged: (_) {
                  if (_noteError != null) setState(() => _noteError = null);
                },
                decoration: InputDecoration(
                  labelText: 'Nota del entrenador (opcional)',
                  hintText: 'Ej: Prioriza técnica >85% con Spotter IA y RPE 8',
                  errorText: _noteError,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: AppTheme.error, fontSize: 12.5)),
              ],
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: brand.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: brand.primary.withValues(alpha: 0.35)),
                ),
                child: Text(
                  '$_durationWeeks semanas · $_daysPerWeek días/sem (${_durationWeeks * _daysPerWeek} sesiones)${_includeDeload ? ' · Con Deload' : ''}',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: brand.secondary),
                ),
              ),
              const SizedBox(height: 12),
              GradientButton(
                label: 'Generar y asignar mesociclo IA',
                icon: Icons.auto_awesome_rounded,
                loading: _submitting,
                onPressed: _submitting ? null : _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
