import 'dart:convert';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../config/api_config.dart';
import '../../config/spanish_labels.dart';
import '../../config/theme.dart';
import '../../models/organization.dart';
import '../../providers/gamification_provider.dart';
import '../../repositories/api_client.dart';
import '../ui/ui.dart';

/// Builds a white-label [BrandTheme] scoped to a specific [OrganizationSummary].
BrandTheme brandThemeFromOrganization(OrganizationSummary org) => BrandTheme.fromColors(
      primary: parseHexColor(org.brandColor, fallback: AppTheme.primary),
      secondary: parseHexColor(org.secondaryColor, fallback: AppTheme.accent),
      isWhiteLabeled: true,
      clubName: org.name,
      clubTagline: org.tagline,
      orgId: org.id,
    );

/// Builds a white-label [BrandTheme] scoped to a [WallboardData] payload.
BrandTheme brandThemeFromWallboard(WallboardData wb) => BrandTheme.fromColors(
      primary: parseHexColor(wb.brandColor, fallback: AppTheme.primary),
      secondary: parseHexColor(wb.secondaryColor, fallback: AppTheme.accent),
      isWhiteLabeled: true,
      clubName: wb.name,
      clubTagline: wb.tagline,
      orgId: wb.organizationId,
    );

/// Shows a SnackBar whose foreground color is guaranteed WCAG-contrasted against [backgroundColor].
void showBrandedSnackBar(
  BuildContext context,
  String message, {
  Color? backgroundColor,
  Duration duration = const Duration(seconds: 3),
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final bg = backgroundColor ?? AppTheme.cardHigh;
  final fg = backgroundColor != null ? pickOnColor(bg) : AppTheme.textPrimary;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      duration: duration,
      backgroundColor: bg,
      content: Text(
        message,
        style: TextStyle(color: fg, fontWeight: FontWeight.w600),
      ),
    ),
  );
}

/// Structured information parsed from a backend `403 PLAN_UPGRADE_REQUIRED` response.
class PlanUpgradeInfo {
  final String message;
  final String? feature;
  final String requiredTier;

  const PlanUpgradeInfo({
    required this.message,
    this.feature,
    required this.requiredTier,
  });
}

PlanUpgradeInfo? parsePlanUpgradeError(Object error) {
  if (error is! DioException) return null;
  if (error.response?.statusCode != 403) return null;
  dynamic data = error.response?.data;
  if (data is String && data.trim().startsWith('{')) {
    try {
      data = jsonDecode(data);
    } catch (_) {
      return null;
    }
  }
  if (data is! Map) return null;
  if (data['code']?.toString().toUpperCase() != 'PLAN_UPGRADE_REQUIRED') return null;
  return PlanUpgradeInfo(
    message: data['error']?.toString().trim().isNotEmpty == true
        ? data['error'].toString().trim()
        : apiErrorMessage(error),
    feature: data['feature']?.toString(),
    requiredTier: data['requiredTier']?.toString().toUpperCase() ?? 'PRO',
  );
}

Future<void> showPlanUpgradeDialog(
  BuildContext context,
  PlanUpgradeInfo info, {
  VoidCallback? onUpgradeTap,
}) {
  final tierLabel = SpanishLabels.subscriptionTierLabel(info.requiredTier);
  final tierColor = SpanishLabels.subscriptionTierColor(info.requiredTier);

  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          Icon(Icons.workspace_premium_rounded, color: tierColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Requiere Plan $tierLabel',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            info.message,
            style: const TextStyle(color: AppTheme.textSecondary, height: 1.4),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: tierColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tierColor.withValues(alpha: 0.45)),
            ),
            child: Row(
              children: [
                Icon(Icons.auto_awesome_rounded, size: 16, color: tierColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Desbloquea esta capacidad activando Plan $tierLabel o una prueba gratuita de 14 días.',
                    style: TextStyle(fontSize: 12, color: tierColor, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cerrar'),
        ),
        if (onUpgradeTap != null)
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              onUpgradeTap();
            },
            icon: const Icon(Icons.upgrade_rounded, size: 18),
            label: Text('Ver Plan $tierLabel'),
          ),
      ],
    ),
  );
}

/// Consistent full-panel upgrade CTA rendered when a tab or screen receives `403 PLAN_UPGRADE_REQUIRED`.
class PlanUpgradeGateCard extends StatelessWidget {
  final PlanUpgradeInfo info;
  final String? title;
  final VoidCallback? onUpgradeTap;

  const PlanUpgradeGateCard({
    super.key,
    required this.info,
    this.title,
    this.onUpgradeTap,
  });

  @override
  Widget build(BuildContext context) {
    final tierLabel = SpanishLabels.subscriptionTierLabel(info.requiredTier);
    final tierColor = SpanishLabels.subscriptionTierColor(info.requiredTier);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ResponsiveContainer.narrow(
          child: AppCard(
            glow: tierColor,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.workspace_premium_rounded, size: 44, color: tierColor),
                const SizedBox(height: 10),
                Text(
                  title ?? 'Requiere Plan $tierLabel',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  info.message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppTheme.textSecondary, height: 1.4),
                ),
                if (onUpgradeTap != null) ...[
                  const SizedBox(height: 14),
                  GradientButton(
                    label: 'Ver Plan $tierLabel',
                    icon: Icons.upgrade_rounded,
                    height: 46,
                    onPressed: onUpgradeTap,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Branded club logo avatar with network image caching and crisp org-type icon fallback.
class ClubLogoAvatar extends StatelessWidget {
  final String? logoUrl;
  final String orgType;
  final Color? accentColor;
  final double size;
  final double radius;

  const ClubLogoAvatar({
    super.key,
    this.logoUrl,
    required this.orgType,
    this.accentColor,
    this.size = 44,
    this.radius = 14,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final bg = accentColor ?? brand.primary;
    final fg = pickOnColor(bg);
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: accentColor == null
            ? brand.brandGradient
            : LinearGradient(
                colors: [bg, Color.lerp(bg, brand.secondary, 0.5) ?? bg],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(
        SpanishLabels.orgTypeIcon(orgType),
        color: accentColor == null ? brand.onBrandGradient : fg,
        size: size * 0.52,
      ),
    );

    if (logoUrl == null || logoUrl!.trim().isEmpty) return fallback;

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: CachedNetworkImage(
        imageUrl: ApiConfig.resolveImageUrl(logoUrl!.trim()),
        width: size,
        height: size,
        fit: BoxFit.cover,
        placeholder: (_, __) => fallback,
        errorWidget: (_, __, ___) => fallback,
      ),
    );
  }
}

/// Full-screen / Wallet-style Member Digital QR Access Pass Sheet.
class MemberPassSheet extends StatelessWidget {
  final OrganizationSummary org;
  final int? streakDays;
  final int? occupancyPercent;
  final VoidCallback? onCheckIn;

  const MemberPassSheet({
    super.key,
    required this.org,
    this.streakDays,
    this.occupancyPercent,
    this.onCheckIn,
  });

  static Future<void> show(
    BuildContext context, {
    required OrganizationSummary org,
    int? streakDays,
    int? occupancyPercent,
    VoidCallback? onCheckIn,
  }) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => MemberPassSheet(
          org: org,
          streakDays: streakDays,
          occupancyPercent: occupancyPercent,
          onCheckIn: onCheckIn,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final brand = brandThemeFromOrganization(org);
    final scopedTheme = AppTheme.buildDarkTheme(brand: brand);
    final statusLabel = SpanishLabels.membershipStatusLabel(org.myMembershipStatus);
    final statusColor = SpanishLabels.membershipStatusColor(org.myMembershipStatus);
    final roleLabel = SpanishLabels.roleLabel(org.myRole, orgType: org.orgType);
    final qrPayload = (org.myQrPayload != null && org.myQrPayload!.trim().isNotEmpty)
        ? org.myQrPayload!.trim()
        : (org.myPassToken ?? '');
    final token = (org.myPassToken ?? '').trim();

    return Theme(
      data: scopedTheme,
      child: Container(
        decoration: const BoxDecoration(
          color: AppTheme.background,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(top: BorderSide(color: AppTheme.border)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: ResponsiveContainer.narrow(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: AppTheme.border,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'PASE DIGITAL WALLET',
                          style: AppTheme.label,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Cerrar pase',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),

                  // Wallet Pass Card
                  Container(
                    decoration: BoxDecoration(
                      color: AppTheme.card,
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(color: brand.primary.withValues(alpha: 0.65), width: 1.5),
                      boxShadow: [
                        BoxShadow(
                          color: brand.primary.withValues(alpha: 0.28),
                          blurRadius: 34,
                          spreadRadius: -6,
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Branded Header Banner
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(gradient: brand.brandGradient),
                          child: Row(
                            children: [
                              ClubLogoAvatar(
                                logoUrl: org.logoUrl,
                                orgType: org.orgType,
                                accentColor: brand.onBrandGradient == AppTheme.background
                                    ? AppTheme.background
                                    : Colors.white.withValues(alpha: 0.2),
                                size: 48,
                                radius: 14,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      SpanishLabels.orgTypeLabel(org.orgType).toUpperCase(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.0,
                                        color: brand.onBrandGradient.withValues(alpha: 0.85),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      org.name,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTheme.display(26, color: brand.onBrandGradient),
                                    ),
                                    if (org.tagline != null && org.tagline!.trim().isNotEmpty)
                                      Text(
                                        org.tagline!.trim(),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: brand.onBrandGradient.withValues(alpha: 0.85),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        // QR Code Area
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                          child: Column(
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                alignment: WrapAlignment.center,
                                children: [
                                  _PassPill(
                                    icon: Icons.verified_user_rounded,
                                    label: statusLabel,
                                    color: statusColor,
                                  ),
                                  _PassPill(
                                    icon: Icons.badge_rounded,
                                    label: roleLabel,
                                    color: brand.secondary,
                                  ),
                                  if (org.myDepartment != null && org.myDepartment!.trim().isNotEmpty)
                                    _PassPill(
                                      icon: Icons.groups_rounded,
                                      label: org.myDepartment!.trim(),
                                      color: brand.primary,
                                    ),
                                  if (streakDays != null && streakDays! > 0)
                                    _PassPill(
                                      icon: Icons.local_fire_department_rounded,
                                      label: '$streakDays días racha',
                                      color: AppTheme.fire,
                                    )
                                  else if (streakDays == null)
                                    const _LiveStreakPassPill(),
                                ],
                              ),
                              const SizedBox(height: 18),

                              // High-contrast 220x220 white QR box
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(22),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.35),
                                      blurRadius: 18,
                                      offset: const Offset(0, 8),
                                    ),
                                  ],
                                ),
                                child: qrPayload.isNotEmpty
                                    ? QrImageView(
                                        data: qrPayload,
                                        version: QrVersions.auto,
                                        size: 220,
                                        padding: EdgeInsets.zero,
                                        backgroundColor: Colors.white,
                                      )
                                    : const SizedBox(
                                        width: 220,
                                        height: 220,
                                        child: Center(
                                          child: Text(
                                            'Pase QR pendiente de activación',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(color: AppTheme.background),
                                          ),
                                        ),
                                      ),
                              ),
                              const SizedBox(height: 16),

                              // Plan name & live occupancy
                              Text(
                                org.myPlanName ?? 'Plan Ilimitado',
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                occupancyPercent != null
                                    ? 'Muestra este QR en el torno o quiosco · Aforo actual $occupancyPercent%'
                                    : 'Muestra este QR en el torno o quiosco de recepción',
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                              ),
                              if (token.isNotEmpty) ...[
                                const SizedBox(height: 16),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: AppTheme.surface,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: AppTheme.border),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            const Text(
                                              'TOKEN DE PASE',
                                              style: AppTheme.label,
                                            ),
                                            const SizedBox(height: 2),
                                            SelectableText(
                                              token,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 14,
                                                letterSpacing: 1.2,
                                                color: AppTheme.textPrimary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      OutlinedButton.icon(
                                        onPressed: () {
                                          Clipboard.setData(ClipboardData(text: qrPayload.isNotEmpty ? qrPayload : token));
                                          AppTheme.tap();
                                          showBrandedSnackBar(
                                            context,
                                            'Pase QR copiado al portapapeles',
                                            backgroundColor: brand.primary,
                                          );
                                        },
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                        ),
                                        icon: const Icon(Icons.copy_rounded, size: 16),
                                        label: const Text('Copiar'),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              if (onCheckIn != null) ...[
                                const SizedBox(height: 16),
                                GradientButton(
                                  label: 'Fichar entrada ahora',
                                  icon: Icons.login_rounded,
                                  onPressed: () {
                                    Navigator.of(context).pop();
                                    onCheckIn!();
                                  },
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LiveStreakPassPill extends ConsumerWidget {
  const _LiveStreakPassPill();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final days = ref.watch(streakProvider).valueOrNull?.currentStreak;
    if (days == null || days <= 0) return const SizedBox.shrink();
    return _PassPill(
      icon: Icons.local_fire_department_rounded,
      label: '$days días racha',
      color: AppTheme.fire,
    );
  }
}

class _PassPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  const _PassPill({required this.icon, required this.label, required this.color});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.55)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color),
              ),
            ),
          ],
        ),
      );
}
