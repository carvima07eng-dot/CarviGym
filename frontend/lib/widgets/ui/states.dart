import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../config/theme.dart';
import 'app_card.dart';
import 'empty_illustrations.dart';
import 'gradient_button.dart';
import 'shimmer_skeleton.dart';

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EmptyScene? scene;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.scene,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return _ObsidianStateView(
      icon: icon,
      title: title,
      message: message,
      actionLabel: actionLabel,
      onAction: onAction,
      scene: scene,
      haloColor: brand.primary,
      iconGradient: brand.brandGradient,
    );
  }
}

class ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  final EmptyScene? scene;

  const ErrorState(this.message, {super.key, this.onRetry, this.scene});

  @override
  Widget build(BuildContext context) {
    return _ObsidianStateView(
      icon: Icons.wifi_off_rounded,
      title: 'Algo ha fallado',
      message: message,
      actionLabel: onRetry == null ? null : 'Reintentar',
      onAction: onRetry,
      scene: scene,
      haloColor: AppTheme.error,
      iconGradient: const LinearGradient(
        colors: [Color(0xFFFF7A90), AppTheme.error],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    );
  }
}

class _ObsidianStateView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EmptyScene? scene;
  final Color haloColor;
  final Gradient iconGradient;

  const _ObsidianStateView({
    required this.icon,
    required this.title,
    required this.haloColor,
    required this.iconGradient,
    this.message,
    this.actionLabel,
    this.onAction,
    this.scene,
  });

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    Widget halo = scene != null
        ? EmptyStateIllustration(
            scene: scene!,
            size: 112,
            primaryColor: scene == EmptyScene.networkOffline ? AppTheme.error : haloColor,
          )
        : Container(
            width: 96,
            height: 96,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  haloColor.withValues(alpha: 0.30),
                  haloColor.withValues(alpha: 0.08),
                  Colors.transparent,
                ],
                stops: const [0.0, 0.56, 1.0],
              ),
            ),
            child: Container(
              width: 72,
              height: 72,
              padding: const EdgeInsets.all(1.1),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: 0.16),
                    haloColor.withValues(alpha: 0.22),
                  ],
                ),
                boxShadow: [
                  BoxShadow(
                    color: haloColor.withValues(alpha: 0.28),
                    blurRadius: 24,
                    spreadRadius: -4,
                  ),
                ],
              ),
              child: Container(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF222238), AppTheme.surface],
                  ),
                ),
                alignment: Alignment.center,
                child: GradientIcon(icon, size: 34, gradient: iconGradient),
              ),
            ),
          );

    if (!disableAnimations) {
      halo = halo.animate().scale(
            duration: 460.ms,
            begin: const Offset(0.86, 0.86),
            end: const Offset(1, 1),
            curve: Curves.easeOutBack,
          );
    }

    Widget content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        halo,
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
            height: 1.25,
            color: AppTheme.textPrimary,
          ),
        ),
        if (message != null) ...[
          const SizedBox(height: 8),
          Text(
            message!,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13.5,
              color: AppTheme.textSecondary,
              height: 1.45,
            ),
          ),
        ],
        if (actionLabel != null) ...[
          const SizedBox(height: 20),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 232),
            child: GradientButton(
              label: actionLabel!,
              onPressed: onAction,
              height: 48,
            ),
          ),
        ],
      ],
    );

    if (!disableAnimations) {
      content = content.animate().fadeIn(duration: 280.ms);
    }

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: content,
        ),
      ),
    );
  }
}

class Skeleton extends StatelessWidget {
  final double height;
  final double? width;
  final double radius;

  const Skeleton({super.key, this.height = 16, this.width, this.radius = 12});

  @override
  Widget build(BuildContext context) => ShimmerBox(
        height: height,
        width: width,
        radius: radius,
      );
}

class SkeletonList extends StatelessWidget {
  final int count;
  final double itemHeight;

  const SkeletonList({super.key, this.count = 5, this.itemHeight = 76});

  @override
  Widget build(BuildContext context) => ShimmerScope(
        child: ListView.separated(
          padding: const EdgeInsets.all(20),
          itemCount: count,
          physics: const NeverScrollableScrollPhysics(),
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (_, __) => Skeleton(height: itemHeight, radius: 20),
        ),
      );
}
