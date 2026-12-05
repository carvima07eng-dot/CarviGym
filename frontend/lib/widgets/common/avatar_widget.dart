import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../config/api_config.dart';
import '../../config/theme.dart';

class AvatarWidget extends StatelessWidget {
  final String? imageUrl;
  final String name;
  final double radius;
  final bool isOnline;

  const AvatarWidget({
    super.key,
    this.imageUrl,
    required this.name,
    this.radius = 20,
    this.isOnline = false,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final trimmed = name.trim();
    final initial = trimmed.isNotEmpty
        ? trimmed.characters.first.toUpperCase()
        : '?';
    final resolvedImageUrl = imageUrl?.trim();
    final safeRadius = radius.isFinite ? math.max(4.0, radius) : 20.0;
    final diameter = safeRadius * 2;
    final rawDpr = MediaQuery.devicePixelRatioOf(context);
    final safeDpr = rawDpr.isFinite && rawDpr > 0 ? rawDpr : 1.0;
    final cachePx = (diameter * safeDpr).round().clamp(64, 256);

    final fallback = Container(
      width: diameter,
      height: diameter,
      alignment: Alignment.center,
      padding: EdgeInsets.all(safeRadius * 0.22),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: brand.brandGradient,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.16),
          width: 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: brand.primary.withValues(alpha: 0.24),
            blurRadius: safeRadius * 0.45,
          ),
        ],
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          initial,
          maxLines: 1,
          style: TextStyle(
            fontSize: safeRadius * 0.82,
            color: brand.onBrandGradient,
            fontWeight: FontWeight.bold,
            height: 1.0,
          ),
        ),
      ),
    );

    final Widget avatar = (resolvedImageUrl != null && resolvedImageUrl.isNotEmpty)
        ? ClipOval(
            child: CachedNetworkImage(
              imageUrl: ApiConfig.resolveImageUrl(resolvedImageUrl),
              width: diameter,
              height: diameter,
              memCacheWidth: cachePx,
              maxWidthDiskCache: cachePx,
              fit: BoxFit.cover,
              placeholder: (_, __) => fallback,
              errorWidget: (_, __, ___) => fallback,
            ),
          )
        : fallback;

    if (!isOnline) {
      return avatar;
    }

    final dotSize = (safeRadius * 0.56).clamp(8.0, 14.0);
    return SizedBox(
      width: diameter,
      height: diameter,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          avatar,
          Positioned(
            right: 0,
            bottom: 0,
            child: Semantics(
              label: 'En línea',
              child: Container(
                key: const Key('avatar_online_dot'),
                width: dotSize,
                height: dotSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.success,
                  border: Border.all(
                    color: AppTheme.background,
                    width: 2.0,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.success.withValues(alpha: 0.65),
                      blurRadius: 6,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
