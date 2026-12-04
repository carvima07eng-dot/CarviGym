import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../config/theme.dart';

/// Smooth sweeping obsidian highlight shimmer block.
///
/// Automatically pauses all repeating ticker activity when
/// `MediaQuery.disableAnimationsOf(context)` is `true` so reduced-motion users
/// and `pumpAndSettle` widget tests never hang.
class ShimmerBox extends StatefulWidget {
  final double? width;
  final double height;
  final double radius;
  final BorderRadiusGeometry? borderRadius;
  final EdgeInsetsGeometry? margin;
  final BoxShape shape;
  final Color? baseColor;
  final Color? highlightColor;
  final Duration period;

  const ShimmerBox({
    super.key,
    this.width,
    this.height = 16,
    this.radius = 12,
    this.borderRadius,
    this.margin,
    this.shape = BoxShape.rectangle,
    this.baseColor,
    this.highlightColor,
    this.period = const Duration(milliseconds: 1450),
  });

  const ShimmerBox.circle({
    super.key,
    required double size,
    this.margin,
    this.baseColor,
    this.highlightColor,
    this.period = const Duration(milliseconds: 1450),
  })  : width = size,
        height = size,
        radius = 0,
        borderRadius = null,
        shape = BoxShape.circle;

  @override
  State<ShimmerBox> createState() => _ShimmerBoxState();
}

class _ShimmerBoxState extends State<ShimmerBox>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _animationsDisabled = false;

  static const Duration _defaultPeriod = Duration(milliseconds: 1450);

  Duration get _safePeriod =>
      widget.period > Duration.zero ? widget.period : _defaultPeriod;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disabled = MediaQuery.disableAnimationsOf(context);
    if (disabled) {
      _animationsDisabled = true;
      _controller?.stop();
    } else {
      _animationsDisabled = false;
      _controller ??= AnimationController(
        vsync: this,
        duration: _safePeriod,
      );
      if (!_controller!.isAnimating) {
        _controller!.repeat();
      }
    }
  }

  @override
  void didUpdateWidget(covariant ShimmerBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.period != widget.period && _controller != null) {
      _controller!.duration = _safePeriod;
      if (!_animationsDisabled) {
        _controller!.repeat();
      }
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final base = widget.baseColor ?? const Color(0xFF171726);
    final highlight = widget.highlightColor ??
        Color.lerp(AppTheme.cardHigh, brand.primary, 0.14) ??
        AppTheme.cardHigh;
    final safeHeight = widget.height.isFinite ? math.max(0.0, widget.height) : 16.0;
    final safeWidth = widget.width == null
        ? null
        : (widget.width!.isFinite ? math.max(0.0, widget.width!) : null);
    final effectiveRadius = widget.shape == BoxShape.circle
        ? null
        : (widget.borderRadius ?? BorderRadius.circular(math.max(0.0, widget.radius)));

    if (_animationsDisabled || _controller == null) {
      return Container(
        width: safeWidth,
        height: safeHeight,
        margin: widget.margin,
        decoration: BoxDecoration(
          shape: widget.shape,
          borderRadius: effectiveRadius,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              highlight.withValues(alpha: 0.45),
              base,
            ],
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.05),
            width: 0.8,
          ),
        ),
      );
    }

    return AnimatedBuilder(
      animation: _controller!,
      builder: (_, __) {
        final t = _controller!.value;
        // Sweep from -1.5 to +2.5 for a calm obsidian specular gleam.
        final center = -1.5 + t * 4.0;
        return Container(
          width: safeWidth,
          height: safeHeight,
          margin: widget.margin,
          decoration: BoxDecoration(
            shape: widget.shape,
            borderRadius: effectiveRadius,
            gradient: LinearGradient(
              begin: Alignment(center - 0.9, -0.35),
              end: Alignment(center + 0.9, 0.35),
              colors: [
                base,
                highlight.withValues(alpha: 0.85),
                Colors.white.withValues(alpha: 0.09),
                highlight.withValues(alpha: 0.70),
                base,
              ],
              stops: const [0.0, 0.35, 0.50, 0.65, 1.0],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.05),
              width: 0.8,
            ),
          ),
        );
      },
    );
  }
}

class _SkeletonSurface extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final double radius;

  const _SkeletonSurface({
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.margin = const EdgeInsets.only(bottom: 14),
    this.radius = 22,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: AppTheme.card.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.07),
          width: 1,
        ),
      ),
      child: child,
    );
  }
}

/// Composite skeleton matching CarviGym's Dashboard layout (Hero + 2×2 Bento + cards).
class DashboardSkeleton extends StatelessWidget {
  final EdgeInsetsGeometry padding;

  const DashboardSkeleton({
    super.key,
    this.padding = const EdgeInsets.fromLTRB(20, 16, 20, 24),
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Cargando panel principal',
      child: ExcludeSemantics(
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Greeting + avatar header
              const Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ShimmerBox(width: 110, height: 12, radius: 6),
                        SizedBox(height: 8),
                        ShimmerBox(width: 185, height: 24, radius: 8),
                      ],
                    ),
                  ),
                  SizedBox(width: 12),
                  ShimmerBox(width: 66, height: 34, radius: 17),
                  SizedBox(width: 10),
                  ShimmerBox.circle(size: 42),
                ],
              ),
              const SizedBox(height: 18),

              // Hero readiness / weekly goal card
              const _SkeletonSurface(
                padding: EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        ShimmerBox.circle(size: 72),
                        SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ShimmerBox(width: 96, height: 11, radius: 6),
                              SizedBox(height: 8),
                              ShimmerBox(height: 20, radius: 8),
                              SizedBox(height: 8),
                              ShimmerBox(width: 140, height: 13, radius: 6),
                            ],
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 16),
                    ShimmerBox(height: 44, radius: 14),
                  ],
                ),
              ),

              // 2x2 Bento KPI grid
              for (var row = 0; row < 2; row++) ...[
                Row(
                  children: [
                    Expanded(
                      child: _bentoTile(),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _bentoTile(),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
              ],

              const SizedBox(height: 6),
              const Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  ShimmerBox(width: 145, height: 18, radius: 7),
                  ShimmerBox(width: 64, height: 14, radius: 7),
                ],
              ),
              const SizedBox(height: 12),

              // Activity preview cards
              for (var i = 0; i < 2; i++)
                const _SkeletonSurface(
                  padding: EdgeInsets.all(16),
                  margin: EdgeInsets.only(bottom: 12),
                  radius: 20,
                  child: Row(
                    children: [
                      ShimmerBox(width: 46, height: 46, radius: 14),
                      SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ShimmerBox(width: 150, height: 15, radius: 7),
                            SizedBox(height: 8),
                            ShimmerBox(width: 105, height: 12, radius: 6),
                          ],
                        ),
                      ),
                      SizedBox(width: 10),
                      ShimmerBox(width: 52, height: 24, radius: 10),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bentoTile() {
    return const _SkeletonSurface(
      padding: EdgeInsets.all(16),
      margin: EdgeInsets.zero,
      radius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              ShimmerBox(width: 34, height: 34, radius: 11),
              ShimmerBox(width: 42, height: 12, radius: 6),
            ],
          ),
          SizedBox(height: 14),
          ShimmerBox(width: 74, height: 24, radius: 8),
          SizedBox(height: 6),
          ShimmerBox(width: 96, height: 11, radius: 5),
        ],
      ),
    );
  }
}

/// Configurable vertical list of obsidian skeleton cards.
class ListCardsSkeleton extends StatelessWidget {
  final int count;
  final double height;
  final EdgeInsetsGeometry padding;
  final double spacing;
  final bool shrinkWrap;
  final ScrollPhysics? physics;

  const ListCardsSkeleton({
    super.key,
    this.count = 5,
    this.height = 82,
    this.padding = const EdgeInsets.all(20),
    this.spacing = 12,
    this.shrinkWrap = true,
    this.physics,
  });

  @override
  Widget build(BuildContext context) {
    final safeCount = count.clamp(0, 30);
    final safeHeight = height.isFinite ? height.clamp(36.0, 240.0) : 82.0;
    final verticalPadding = safeHeight < 60 ? 8.0 : 12.0;
    final innerHeight = math.max(16.0, safeHeight - verticalPadding * 2);
    final thumbSize = math.min(innerHeight, (safeHeight - 28).clamp(24.0, 48.0));
    final primaryLineHeight = math.min(14.0, innerHeight);
    final showSecondLine = innerHeight >= 33.0;
    final pillHeight = math.min(22.0, innerHeight);

    return Semantics(
      label: 'Cargando lista',
      child: ExcludeSemantics(
        child: ListView.separated(
          padding: padding,
          itemCount: safeCount,
          shrinkWrap: shrinkWrap,
          primary: false,
          physics: physics ?? const NeverScrollableScrollPhysics(),
          separatorBuilder: (_, __) => SizedBox(height: spacing),
          itemBuilder: (_, index) {
            final lineWidth = index.isEven ? 160.0 : 128.0;
            return Container(
              height: safeHeight,
              padding: EdgeInsets.symmetric(
                horizontal: 16,
                vertical: verticalPadding,
              ),
              decoration: BoxDecoration(
                color: AppTheme.card.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.07),
                ),
              ),
              child: Row(
                children: [
                  ShimmerBox(
                    width: thumbSize,
                    height: thumbSize,
                    radius: math.min(14.0, thumbSize * 0.35),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ShimmerBox(
                          width: lineWidth,
                          height: primaryLineHeight,
                          radius: 7,
                        ),
                        if (showSecondLine) ...[
                          const SizedBox(height: 8),
                          const ShimmerBox(width: 100, height: 11, radius: 5),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  ShimmerBox(width: 44, height: pillHeight, radius: 9),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Obsidian analytics chart placeholder skeleton.
class ChartSkeleton extends StatelessWidget {
  final double height;
  final bool showHeader;
  final bool showLegend;

  const ChartSkeleton({
    super.key,
    this.height = 220,
    this.showHeader = true,
    this.showLegend = true,
  });

  static const _barFactors = [0.42, 0.72, 0.56, 0.90, 0.64, 0.82, 0.50, 0.76];

  @override
  Widget build(BuildContext context) {
    final safeHeight = height.isFinite ? height : 220.0;
    final plotHeight = (safeHeight - (showHeader ? 50 : 0) - (showLegend ? 36 : 0))
        .clamp(68.0, 260.0);

    return Semantics(
      label: 'Cargando gráfica',
      child: ExcludeSemantics(
        child: _SkeletonSurface(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showHeader) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 140),
                        child: const ShimmerBox(height: 16, radius: 7),
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Flexible(
                      flex: 0,
                      child: ShimmerBox(width: 68, height: 24, radius: 10),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              ],
              SizedBox(
                height: plotHeight,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < _barFactors.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: ShimmerBox(
                          height: plotHeight * _barFactors[i],
                          radius: 8,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (showLegend) ...[
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 56),
                        child: const ShimmerBox(height: 10, radius: 5),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 56),
                        child: const ShimmerBox(height: 10, radius: 5),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 56),
                        child: const ShimmerBox(height: 10, radius: 5),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Composite skeleton tailored for Club Hub & B2B screens.
class ClubSkeleton extends StatelessWidget {
  final EdgeInsetsGeometry padding;

  const ClubSkeleton({
    super.key,
    this.padding = const EdgeInsets.fromLTRB(20, 16, 20, 24),
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Cargando club',
      child: ExcludeSemantics(
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Branded club hero banner
              const _SkeletonSurface(
                padding: EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        ShimmerBox(width: 56, height: 56, radius: 18),
                        SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ShimmerBox(width: 160, height: 20, radius: 8),
                              SizedBox(height: 8),
                              ShimmerBox(width: 120, height: 12, radius: 6),
                            ],
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 16),
                    ShimmerBox(height: 10, radius: 5),
                    SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(child: ShimmerBox(height: 38, radius: 12)),
                        SizedBox(width: 10),
                        Expanded(child: ShimmerBox(height: 38, radius: 12)),
                      ],
                    ),
                  ],
                ),
              ),

              // 3-column KPI strip
              Row(
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    if (i > 0) const SizedBox(width: 10),
                    const Expanded(
                      child: _SkeletonSurface(
                        padding: EdgeInsets.all(14),
                        margin: EdgeInsets.only(bottom: 14),
                        radius: 18,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ShimmerBox(width: 44, height: 20, radius: 7),
                            SizedBox(height: 6),
                            ShimmerBox(width: 58, height: 10, radius: 5),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),

              // Classes / members preview rows
              const ShimmerBox(width: 140, height: 16, radius: 7),
              const SizedBox(height: 12),
              for (var i = 0; i < 3; i++)
                const _SkeletonSurface(
                  padding: EdgeInsets.all(16),
                  margin: EdgeInsets.only(bottom: 12),
                  radius: 20,
                  child: Row(
                    children: [
                      ShimmerBox.circle(size: 42),
                      SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ShimmerBox(width: 140, height: 14, radius: 6),
                            SizedBox(height: 7),
                            ShimmerBox(width: 92, height: 11, radius: 5),
                          ],
                        ),
                      ),
                      SizedBox(width: 8),
                      ShimmerBox(width: 64, height: 28, radius: 10),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
