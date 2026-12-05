import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../config/api_config.dart';
import '../../config/theme.dart';

class AvatarWidget extends StatelessWidget {
  final String? imageUrl;
  final String name;
  final double radius;

  const AvatarWidget({super.key, this.imageUrl, required this.name, this.radius = 20});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final trimmed = name.trim();
    final initial = trimmed.isNotEmpty
        ? trimmed.characters.first.toUpperCase()
        : '?';
    final resolvedImageUrl = imageUrl?.trim();
    final fallback = Container(
      width: radius * 2,
      height: radius * 2,
      alignment: Alignment.center,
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
            blurRadius: radius * 0.45,
          ),
        ],
      ),
      child: Text(
        initial,
        style: TextStyle(
          fontSize: radius * 0.8,
          color: brand.onBrandGradient,
          fontWeight: FontWeight.bold,
          height: 1.0,
        ),
      ),
    );
    if (resolvedImageUrl != null && resolvedImageUrl.isNotEmpty) {
      return ClipOval(
        child: CachedNetworkImage(
          imageUrl: ApiConfig.resolveImageUrl(resolvedImageUrl),
          width: radius * 2,
          height: radius * 2,
          fit: BoxFit.cover,
          placeholder: (_, __) => fallback,
          errorWidget: (_, __, ___) => fallback,
        ),
      );
    }
    return fallback;
  }
}
