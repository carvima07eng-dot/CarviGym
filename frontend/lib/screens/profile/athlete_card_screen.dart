import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../config/leagues.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../features/anatomy3d/anatomy3d.dart';
import '../../models/gamification.dart';
import '../../models/organization.dart';
import '../../models/progress.dart';
import '../../models/ranking.dart';
import '../../models/recovery.dart';
import '../../models/stats.dart';
import '../../models/user.dart';
import '../../providers/gamification_provider.dart';
import '../../providers/organization_provider.dart';
import '../../providers/progress_provider.dart';
import '../../providers/ranking_provider.dart';
import '../../providers/social_provider.dart';
import '../../providers/stats_provider.dart';
import '../../providers/user_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/social_repository.dart';
import '../../services/report_exporter.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/symmetry_radar.dart';
import '../../widgets/ui/aurora_background.dart';
import '../../widgets/ui/ui.dart';

class AthleteRatings {
  final int ovr;
  final int strength;
  final int volume;
  final int consistency;
  final int symmetry;
  final int verifiedPrs;
  final String archetype;

  const AthleteRatings({
    required this.ovr,
    required this.strength,
    required this.volume,
    required this.consistency,
    required this.symmetry,
    required this.verifiedPrs,
    required this.archetype,
  });

  static AthleteRatings compute({
    required UserProfile user,
    required List<UserRank> ranks,
    required List<PersonalRecord> prs,
    Progress? progress,
    Streak? streak,
    Recovery? recovery,
  }) {
    final maxPoints = ranks.isEmpty
        ? 0
        : ranks.map((r) => r.rankPoints).reduce(math.max);
    final top1rm = prs.isEmpty
        ? 0.0
        : prs.map((p) => p.best1RM).reduce(math.max);

    // Spread FUE across the full 0..6000 rank-point curve + 0..220 kg top 1RM
    // so athletes don't prematurely cap at 99 in GOLD_1.
    final ptsScore = (maxPoints.clamp(0, 6000) / 6000.0) * 44.0;
    final prScore = (top1rm.clamp(0.0, 220.0) / 220.0) * 10.0;
    final strength = (45 + ptsScore + prScore).round().clamp(45, 99);

    // Volume scales smoothly from logged workouts and earned level.
    final workoutVol = math.min(36.0, user.totalWorkouts * 0.55);
    final levelVol = math.min(18.0, math.max(0, (progress?.level.level ?? 1) - 1) * 1.2);
    final volume = (45 + workoutVol + levelVol).round().clamp(45, 99);

    // Consistency reflects real streak + completed workouts (zero free points from weeklyGoal).
    final streakScore = math.min(
      28.0,
      (streak?.currentStreak ?? 0) * 1.6 + (streak?.longestStreak ?? 0) * 0.7,
    );
    final habitScore = math.min(26.0, user.totalWorkouts * 0.45);
    final consistency = (45 + streakScore + habitScore).round().clamp(45, 99);

    // Symmetry starts at a realistic baseline (58) for 0-workout brand-new accounts
    // instead of inflating to ~85 when biomechanics has no sets logged yet.
    final hasWorkoutData = user.totalWorkouts > 0 || ranks.isNotEmpty;
    final radarSim = ranks.isEmpty ? 58 : symmetryScore(ranks);
    final bio = recovery?.biomechanics;
    final bioHasData = bio != null && bio.setsLast7Days > 0;
    final bioSim = bioHasData ? bio.balanceScore : radarSim;
    final symmetry = hasWorkoutData
        ? ((radarSim * 0.55) + (bioSim * 0.45)).round().clamp(45, 99)
        : 58;

    final verifiedPrs = prs.where((p) => p.verified).length;
    final verifiedBoost = math.min(4, verifiedPrs);
    final ovr = (strength * 0.32 +
            volume * 0.24 +
            consistency * 0.24 +
            symmetry * 0.20 +
            verifiedBoost)
        .round()
        .clamp(50, 99);

    final archetype = switch (user.fitnessGoal) {
      'STRENGTH' => 'TITÁN DE FUERZA',
      'HYPERTROPHY' => 'ESCULTOR DE HIERRO',
      'FAT_LOSS' => 'ATLETA HÍBRIDO',
      'ENDURANCE' => 'MOTOR INCANSABLE',
      _ => ovr >= 85 ? 'LEYENDA DEL GYM' : 'GUERRERO CARVIGYM',
    };

    return AthleteRatings(
      ovr: ovr,
      strength: strength,
      volume: volume,
      consistency: consistency,
      symmetry: symmetry,
      verifiedPrs: verifiedPrs,
      archetype: archetype,
    );
  }
}

class AthleteCardScreen extends ConsumerStatefulWidget {
  const AthleteCardScreen({super.key});

  @override
  ConsumerState<AthleteCardScreen> createState() => _AthleteCardScreenState();
}

class _AthleteCardScreenState extends ConsumerState<AthleteCardScreen> {
  final _cardKey = GlobalKey();
  double _tiltX = 0.0;
  double _tiltY = 0.0;
  bool _sharing = false;
  bool _shared = false;
  bool _exportingPng = false;
  bool _show3dAvatar = false;

  void _updateTilt(Offset localPosition, Size fallbackSize) {
    final box = _cardKey.currentContext?.findRenderObject() as RenderBox?;
    final size = (box != null && box.hasSize && box.size.width > 0 && box.size.height > 0)
        ? box.size
        : fallbackSize;
    final nx = ((localPosition.dx / size.width) * 2.0 - 1.0).clamp(-1.0, 1.0);
    final ny = ((localPosition.dy / size.height) * 2.0 - 1.0).clamp(-1.0, 1.0);
    setState(() {
      _tiltY = nx * 0.26;
      _tiltX = -ny * 0.22;
    });
  }

  void _resetTilt() {
    if (_tiltX == 0.0 && _tiltY == 0.0) return;
    setState(() {
      _tiltX = 0.0;
      _tiltY = 0.0;
    });
  }

  Future<void> _exportCardPng(UserProfile user) async {
    if (_exportingPng) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _exportingPng = true;
      _tiltX = 0.0;
      _tiltY = 0.0;
    });
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final boundary =
          _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        messenger.showSnackBar(
          errorSnackBar('No se pudo capturar la carta en este momento'),
        );
        return;
      }
      final image = await boundary.toImage(pixelRatio: 3.0);
      try {
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        if (byteData == null) {
          if (mounted) {
            messenger.showSnackBar(
              errorSnackBar('Error al codificar la imagen HD'),
            );
          }
          return;
        }
        final bytes = byteData.buffer.asUint8List();
        final safeUser = user.username.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
        final path = await ReportExporter.exportPngBytes(
          bytes,
          'carvigym_carta_${safeUser.isEmpty ? 'atleta' : safeUser}.png',
        );
        if (!mounted) return;
        if (path != null && path.isNotEmpty) {
          AppTheme.celebrate();
          messenger.showSnackBar(
            SnackBar(content: Text('Carta HD guardada en $path')),
          );
        } else if (kIsWeb) {
          AppTheme.celebrate();
          messenger.showSnackBar(
            SnackBar(
              content: Text('Imagen HD generada (${(bytes.length / 1024).round()} KB)'),
            ),
          );
        } else {
          messenger.showSnackBar(
            errorSnackBar('No se pudo guardar la imagen HD en el dispositivo'),
          );
        }
      } finally {
        image.dispose();
      }
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(
          errorSnackBar('No se pudo exportar la imagen HD'),
        );
      }
    } finally {
      if (mounted) setState(() => _exportingPng = false);
    }
  }

  Future<void> _shareToFeed(UserProfile user, AthleteRatings ratings, String? bestRank) async {
    if (_sharing || _shared) return;
    setState(() => _sharing = true);
    try {
      final rankText = bestRank != null ? RankInfo.of(bestRank).label : 'En ascenso';
      final content = 'Mi Carta CarviGym · OVR ${ratings.ovr} (${ratings.archetype})\n'
          'FUE ${ratings.strength} · VOL ${ratings.volume} · CON ${ratings.consistency} · SIM ${ratings.symmetry}\n'
          'Mejor rango: $rankText'
          '${ratings.verifiedPrs > 0 ? ' · ${ratings.verifiedPrs} PRs verificados con Spotter IA ✓' : ''}';
      await ref.read(socialRepositoryProvider).createPost(
            content: content,
            postType: 'ACHIEVEMENT',
          );
      if (!mounted) return;
      ref.invalidate(feedProvider(0));
      ref.invalidate(paginatedFeedProvider('friends'));
      AppTheme.celebrate();
      setState(() => _shared = true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Carta compartida en el feed social')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(errorSnackBar(apiErrorMessage(e)));
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final profileAsync = ref.watch(myProfileProvider);
    final ranksAsync = ref.watch(myRanksProvider);
    final prsAsync = ref.watch(personalRecordsProvider);
    final progressAsync = ref.watch(progressProvider);
    final streakAsync = ref.watch(streakProvider);
    final recoveryAsync = ref.watch(recoveryProvider);
    final ranks = ranksAsync.valueOrNull ?? const <UserRank>[];
    final prs = prsAsync.valueOrNull ?? const <PersonalRecord>[];
    final progress = progressAsync.valueOrNull;
    final streak = streakAsync.valueOrNull;
    final recovery = recoveryAsync.valueOrNull;
    final activeOrg = ref.watch(activeOrganizationProvider);
    final statsReady = !ranksAsync.isLoading &&
        !prsAsync.isLoading &&
        !progressAsync.isLoading &&
        !streakAsync.isLoading &&
        !recoveryAsync.isLoading;

    return Scaffold(
      appBar: AppBar(title: const Text('Carta de Atleta 3D')),
      body: AuroraBackground(
        colors: [brand.primary, brand.secondary, AppTheme.hot],
        child: profileAsync.when(
          loading: () => Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: const Padding(
                padding: EdgeInsets.all(20),
                child: ShimmerBox(height: 460, radius: 28),
              ),
            ),
          ),
          error: (e, _) => ErrorState(
            apiErrorMessage(e),
            onRetry: () => ref.invalidate(myProfileProvider),
          ),
          data: (user) {
            final ratings = AthleteRatings.compute(
              user: user,
              ranks: ranks,
              prs: prs,
              progress: progress,
              streak: streak,
              recovery: recovery,
            );
            final bestRank = ranks.isEmpty
                ? null
                : ranks.reduce((a, b) => a.rankPoints >= b.rankPoints ? a : b);

            return RefreshIndicator(
              color: brand.primary,
              backgroundColor: AppTheme.card,
              onRefresh: () async {
                await Future.wait([
                  ref.refresh(myProfileProvider.future).then<void>((_) {}, onError: (_) {}),
                  ref.refresh(myRanksProvider.future).then<void>((_) {}, onError: (_) {}),
                  ref.refresh(personalRecordsProvider.future).then<void>((_) {}, onError: (_) {}),
                  ref.refresh(progressProvider.future).then<void>((_) {}, onError: (_) {}),
                  ref.refresh(streakProvider.future).then<void>((_) {}, onError: (_) {}),
                  ref.refresh(recoveryProvider.future).then<void>((_) {}, onError: (_) {}),
                  ref.refresh(myOrganizationsProvider.future).then<void>((_) {}, onError: (_) {}),
                ]);
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 48),
                children: [
                  ResponsiveContainer(
                    maxWidth: 820,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 280),
                            child: Container(
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                color: AppTheme.surface.withValues(alpha: 0.9),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: AppTheme.border),
                              ),
                              child: Row(
                                children: [
                                  _CardModeTab(
                                    label: 'Carta',
                                    icon: Icons.badge_rounded,
                                    selected: !_show3dAvatar,
                                    brand: brand,
                                    onTap: () {
                                      AppTheme.tap();
                                      setState(() => _show3dAvatar = false);
                                    },
                                  ),
                                  const SizedBox(width: 4),
                                  _CardModeTab(
                                    label: 'Avatar 3D',
                                    icon: Icons.view_in_ar_rounded,
                                    selected: _show3dAvatar,
                                    brand: brand,
                                    onTap: () {
                                      AppTheme.tap();
                                      setState(() => _show3dAvatar = true);
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 340),
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                final cardW = constraints.maxWidth;
                                final minCardH = cardW * 1.38;
                                final fallbackSize = Size(cardW, minCardH);
                                return MouseRegion(
                                  onHover: (e) => _updateTilt(e.localPosition, fallbackSize),
                                  onExit: (_) => _resetTilt(),
                                  child: Listener(
                                    behavior: HitTestBehavior.translucent,
                                    onPointerMove: (e) => _updateTilt(e.localPosition, fallbackSize),
                                    onPointerUp: (_) => _resetTilt(),
                                    onPointerCancel: (_) => _resetTilt(),
                                    child: TweenAnimationBuilder<Offset>(
                                      tween: Tween(begin: Offset.zero, end: Offset(_tiltX, _tiltY)),
                                      duration: MediaQuery.disableAnimationsOf(context)
                                          ? Duration.zero
                                          : const Duration(milliseconds: 140),
                                      curve: Curves.easeOutCubic,
                                      builder: (_, tilt, child) {
                                        final m = Matrix4.identity()
                                          ..setEntry(3, 2, 0.0014)
                                          ..rotateX(tilt.dx)
                                          ..rotateY(tilt.dy);
                                        return Transform(
                                          alignment: Alignment.center,
                                          transform: m,
                                          child: RepaintBoundary(
                                            key: _cardKey,
                                            child: _HoloCardSurface(
                                              width: cardW,
                                              minHeight: minCardH,
                                              tiltX: tilt.dx,
                                              tiltY: tilt.dy,
                                              user: user,
                                              ratings: ratings,
                                              ranks: ranks,
                                              bestRank: bestRank,
                                              progress: progress,
                                              streak: streak,
                                              activeOrg: activeOrg,
                                              show3dAvatar: _show3dAvatar,
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 380),
                            child: GradientButton(
                              label: _shared ? 'Carta compartida en tu feed' : 'Compartir carta en el feed',
                              icon: _shared ? Icons.check_rounded : Icons.ios_share_rounded,
                              loading: _sharing,
                              gradient: _shared ? AppTheme.successGradient : brand.brandGradient,
                              onPressed: (_shared || _sharing || !statsReady)
                                  ? null
                                  : () => _shareToFeed(user, ratings, bestRank?.currentRank),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 380),
                            child: SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                key: const Key('athlete_card_export_png_button'),
                                onPressed: (!_exportingPng && statsReady)
                                    ? () => _exportCardPng(user)
                                    : null,
                                icon: _exportingPng
                                    ? AppSpinner(size: 18, strokeWidth: 2.2, color: brand.secondary)
                                    : Icon(Icons.high_quality_rounded, color: brand.secondary),
                                label: Text(
                                  _exportingPng
                                      ? 'Generando imagen 3× HD...'
                                      : 'Guardar / Compartir imagen HD',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          _show3dAvatar
                              ? 'Tu avatar 3D metálico refleja el rango de cada grupo muscular.'
                              : 'Arrastra o mueve el cursor sobre tu carta para activar el reflejo holográfico 3D.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _CardModeTab extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final BrandTheme brand;
  final VoidCallback onTap;

  const _CardModeTab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.brand,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? brand.onBrandGradient : AppTheme.textSecondary;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return Expanded(
      child: Pressable(
        onTap: onTap,
        pressedScale: 0.97,
        child: AnimatedContainer(
          duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            gradient: selected ? brand.brandGradient : null,
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: fg),
                const SizedBox(width: 6),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HoloCardSurface extends StatelessWidget {
  final double width;
  final double minHeight;
  final double tiltX;
  final double tiltY;
  final UserProfile user;
  final AthleteRatings ratings;
  final List<UserRank> ranks;
  final UserRank? bestRank;
  final Progress? progress;
  final Streak? streak;
  final OrganizationSummary? activeOrg;
  final bool show3dAvatar;

  const _HoloCardSurface({
    required this.width,
    required this.minHeight,
    required this.tiltX,
    required this.tiltY,
    required this.user,
    required this.ratings,
    required this.ranks,
    required this.bestRank,
    required this.progress,
    required this.streak,
    this.activeOrg,
    this.show3dAvatar = false,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final orgColor = activeOrg != null
        ? ensureDarkSurfaceLegibility(parseHexColor(activeOrg!.brandColor, fallback: brand.primary))
        : null;
    final tierColor = bestRank != null
        ? RankInfo.of(bestRank!.currentRank).style.main
        : (orgColor ?? brand.secondary);
    final tierGlow = bestRank != null
        ? RankInfo.of(bestRank!.currentRank).style.glow
        : (orgColor ?? brand.primary);
    final league = progress != null ? leagueStyle(progress!.league).label : 'Bronce';

    final shimmerAlignStart = Alignment(-1.2 + tiltY * 3.5, -1.2 - tiltX * 3.5);
    final shimmerAlignEnd = Alignment(1.2 + tiltY * 3.5, 1.2 - tiltX * 3.5);

    return Container(
      width: width,
      constraints: BoxConstraints(minHeight: minHeight),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            tierColor.withValues(alpha: 0.95),
            orgColor ?? brand.primary,
            brand.secondary,
            tierGlow,
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: tierGlow.withValues(alpha: 0.45),
            blurRadius: 34,
            offset: Offset(-tiltY * 30, tiltX * 30 + 12),
          ),
        ],
      ),
      padding: const EdgeInsets.all(2.8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(25.5),
        child: Stack(
          children: [
            // Deep metallic base filling natural or min card height
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFF1D173A), Color(0xFF0E1328), Color(0xFF0A0B16)],
                  ),
                ),
              ),
            ),

            // Holographic rainbow foil glare responding to 3D tilt
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: shimmerAlignStart,
                      end: shimmerAlignEnd,
                      colors: [
                        Colors.transparent,
                        const Color(0xFF00D9FF).withValues(alpha: 0.14),
                        const Color(0xFFFF4D8D).withValues(alpha: 0.16),
                        const Color(0xFFFFE27A).withValues(alpha: 0.14),
                        const Color(0xFF22D39B).withValues(alpha: 0.12),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Card foreground content — scales cleanly at 360px / 1.25x without clipping
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: math.max(0, minHeight - 5.6)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Top row: OVR rating + badges
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  '${ratings.ovr}',
                                  style: AppTheme.display(54, color: tierColor),
                                ),
                              ),
                              Text(
                                'OVR · NIVEL ${progress?.level.level ?? 1}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.1,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.45),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: tierColor.withValues(alpha: 0.65)),
                                ),
                                child: Text(
                                  'LIGA ${league.toUpperCase()}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: tierColor,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ),
                              if (bestRank != null) ...[
                                const SizedBox(height: 6),
                                RankEmblem(bestRank!.currentRank, size: 40),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    // Center: Holographic Card Face OR 3D Metallic Muscle Rank Avatar
                    AnimatedSwitcher(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 260),
                      child: show3dAvatar
                          ? Column(
                              key: const ValueKey('avatar-3d'),
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AnatomyViewer3D.ranks(
                                  {for (final r in ranks) r.muscleGroup: r.currentRank},
                                  height: 235,
                                  compact: true,
                                  interactive: false,
                                  autoRotate: true,
                                  showControls: false,
                                  accentColor: tierColor,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  user.name.toUpperCase(),
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTheme.display(24),
                                ),
                                Text(
                                  ranks.isEmpty
                                      ? 'AVATAR 3D · SIN RANGOS AÚN'
                                      : 'AVATAR 3D · ${ranks.length} ${ranks.length == 1 ? 'MÚSCULO RANQUEADO' : 'MÚSCULOS RANQUEADOS'}',
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.1,
                                    color: tierColor,
                                  ),
                                ),
                              ],
                            )
                          : Column(
                              key: const ValueKey('card-face'),
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(3.5),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: LinearGradient(
                                      colors: [tierColor, orgColor ?? brand.secondary, AppTheme.hot],
                                    ),
                                    boxShadow: [
                                      BoxShadow(color: tierColor.withValues(alpha: 0.45), blurRadius: 20),
                                    ],
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: const BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Color(0xFF0E1328),
                                    ),
                                    child: AvatarWidget(
                                      imageUrl: user.profileImageUrl,
                                      name: user.name,
                                      radius: 42,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  user.name.toUpperCase(),
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTheme.display(28),
                                ),
                                Text(
                                  ratings.archetype,
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.4,
                                    color: brand.secondary,
                                  ),
                                ),
                                if (activeOrg != null && activeOrg!.name.trim().isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: (orgColor ?? brand.primary).withValues(alpha: 0.2),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: (orgColor ?? brand.primary).withValues(alpha: 0.65),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.apartment_rounded,
                                          size: 12,
                                          color: orgColor ?? brand.primary,
                                        ),
                                        const SizedBox(width: 5),
                                        Flexible(
                                          child: Text(
                                            activeOrg!.name.toUpperCase(),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: 0.8,
                                              color: orgColor ?? brand.primary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                    ),

                    const SizedBox(height: 12),

                    // Bottom section: chips + divider + 4 RPG attributes
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (ratings.verifiedPrs > 0)
                              _CardChip(
                                icon: Icons.verified_rounded,
                                text: '${ratings.verifiedPrs} PRs VERIFICADOS',
                                color: AppTheme.success,
                              ),
                            _CardChip(
                              icon: Icons.local_fire_department_rounded,
                              text: 'RACHA ${streak?.currentStreak ?? 0}d',
                              color: AppTheme.fire,
                            ),
                            _CardChip(
                              icon: Icons.fitness_center_rounded,
                              text: '${user.totalWorkouts} ENTRENOS',
                              color: brand.secondary,
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Divider(color: Colors.white.withValues(alpha: 0.14), height: 1),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            _StatPill('FUE', ratings.strength, AppTheme.fire),
                            _StatPill('VOL', ratings.volume, brand.primary),
                            _StatPill('CON', ratings.consistency, AppTheme.success),
                            _StatPill('SIM', ratings.symmetry, brand.secondary),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CardChip extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;

  const _CardChip({required this.icon, required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 12, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: color),
          ),
        ),
      ]),
    );
  }
}

class _StatPill extends StatelessWidget {
  final String label;
  final int value;
  final Color color;

  const _StatPill(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('$value', style: AppTheme.display(26, color: color)),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: AppTheme.textSecondary,
              letterSpacing: 1.0,
            ),
          ),
        ],
      ),
    );
  }
}
