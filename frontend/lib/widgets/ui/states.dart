import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:shimmer/shimmer.dart';
import '../../config/theme.dart';
import 'app_card.dart';
import 'gradient_button.dart';

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  const EmptyState({super.key, required this.icon, required this.title, this.message,
    this.actionLabel, this.onAction});

  @override
  Widget build(BuildContext context) => Center(child: SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 96, height: 96,
        decoration: BoxDecoration(shape: BoxShape.circle,
          gradient: RadialGradient(colors: [AppTheme.primary.withValues(alpha: 0.35), Colors.transparent])),
        child: GradientIcon(icon, size: 48),
      ).animate().scale(duration: 500.ms, curve: Curves.elasticOut),
      const SizedBox(height: 16),
      Text(title, textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      if (message != null) ...[
        const SizedBox(height: 8),
        Text(message!, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.textSecondary)),
      ],
      if (actionLabel != null) ...[
        const SizedBox(height: 20),
        SizedBox(width: 220, child: GradientButton(label: actionLabel!, onPressed: onAction, height: 48)),
      ],
    ]).animate().fadeIn(duration: 300.ms),
  ));
}

class ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  const ErrorState(this.message, {super.key, this.onRetry});

  @override
  Widget build(BuildContext context) => EmptyState(
    icon: Icons.wifi_off_rounded, title: 'Algo ha fallado', message: message,
    actionLabel: onRetry == null ? null : 'Reintentar', onAction: onRetry);
}

class Skeleton extends StatelessWidget {
  final double height;
  final double? width;
  final double radius;
  const Skeleton({super.key, this.height = 16, this.width, this.radius = 12});

  @override
  Widget build(BuildContext context) => Shimmer.fromColors(
    baseColor: AppTheme.card, highlightColor: AppTheme.cardHigh,
    child: Container(height: height, width: width,
      decoration: BoxDecoration(color: AppTheme.card, borderRadius: BorderRadius.circular(radius))),
  );
}

class SkeletonList extends StatelessWidget {
  final int count;
  final double itemHeight;
  const SkeletonList({super.key, this.count = 5, this.itemHeight = 76});

  @override
  Widget build(BuildContext context) => ListView.separated(
    padding: const EdgeInsets.all(20), itemCount: count,
    physics: const NeverScrollableScrollPhysics(),
    separatorBuilder: (_, __) => const SizedBox(height: 12),
    itemBuilder: (_, __) => Skeleton(height: itemHeight, radius: 20),
  );
}
