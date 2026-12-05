import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import '../../config/theme.dart';
import '../../config/tokens.dart';
import 'pressable.dart';

ThemeData _mergeBrandExtension(ThemeData base, BrandTheme brand) {
  final merged = Map<Object, ThemeExtension<dynamic>>.of(base.extensions);
  merged[BrandTheme] = brand;
  return base.copyWith(extensions: merged.values);
}

/// Opens a signature CarviGym obsidian modal bottom sheet with:
/// - `30px` top specular rim
/// - Frosted `38×4.5px` drag pill
/// - Desktop centering capped at [maxWidth] (default `600`)
/// - Optional white-label [scopedBrand] propagation (automatically inherits caller's [BrandTheme])
/// - Automatic keyboard inset handling ([handleKeyboardInsets])
Future<T?> showObsidianSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  BrandTheme? scopedBrand,
  double maxWidth = 600,
  bool isDismissible = true,
  bool enableDrag = true,
  bool showDragHandle = true,
  bool handleKeyboardInsets = true,
  bool useRootNavigator = false,
  EdgeInsetsGeometry? padding,
}) {
  final parentBrand = scopedBrand ?? BrandTheme.of(context);
  final safeMaxWidth = maxWidth.isFinite ? math.max(120.0, maxWidth) : 600.0;

  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    useRootNavigator: useRootNavigator,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.68),
    builder: (sheetContext) {
      final screenHeight = MediaQuery.sizeOf(sheetContext).height;
      final viewPadding = MediaQuery.viewPaddingOf(sheetContext);
      final rawInset =
          handleKeyboardInsets ? MediaQuery.viewInsetsOf(sheetContext).bottom : 0.0;

      return Theme(
        data: _mergeBrandExtension(Theme.of(sheetContext), parentBrand),
        child: LayoutBuilder(
          builder: (ctx, constraints) {
            final slotHeight = constraints.maxHeight.isFinite
                ? constraints.maxHeight
                : math.max(0.0, screenHeight - viewPadding.top);
            // `useSafeArea: true` on showModalBottomSheet already lifts the bottom edge
            // by bottom safe area, so only apply the keyboard delta above that lift.
            final safeBottomConsumed = math.max(
              0.0,
              screenHeight - viewPadding.top - slotHeight,
            );
            final keyboardDelta = math.max(0.0, rawInset - safeBottomConsumed);
            // Always preserve room for drag pill + compact content so extreme landscape
            // keyboards can never force a negative-height RenderFlex overflow.
            final minSheetReserve = showDragHandle ? 64.0 : 40.0;
            final double effectiveInset = keyboardDelta > 0
                ? keyboardDelta
                    .clamp(0.0, math.max(0.0, slotHeight - minSheetReserve))
                    .toDouble()
                : 0.0;
            final availableAboveKeyboard =
                math.max(0.0, slotHeight - effectiveInset);
            final maxHeight = math.min(screenHeight * 0.92, availableAboveKeyboard);

            return Padding(
              padding: EdgeInsets.only(bottom: effectiveInset),
              child: Align(
                alignment: Alignment.bottomCenter,
                heightFactor: 1.0,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: safeMaxWidth,
                    maxHeight: maxHeight,
                  ),
                  child: Container(
                    key: const Key('obsidian_sheet_surface'),
                    width: double.infinity,
                    decoration: BoxDecoration(
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(AppRadii.sheet),
                      ),
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0xFF212136),
                          AppTheme.card,
                          AppTheme.surface,
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.52),
                          blurRadius: 36,
                          offset: const Offset(0, -10),
                        ),
                        BoxShadow(
                          color: parentBrand.primary.withValues(alpha: 0.14),
                          blurRadius: 28,
                          spreadRadius: -8,
                          offset: const Offset(0, -4),
                        ),
                      ],
                    ),
                    child: CustomPaint(
                      foregroundPainter: _SheetTopSpecularRimPainter(
                        radius: AppRadii.sheet,
                        accentColor: parentBrand.primary,
                      ),
                      child: SafeArea(
                        top: false,
                        bottom: rawInset <= 0,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (showDragHandle && availableAboveKeyboard >= 44)
                              Semantics(
                                label: 'Desliza hacia abajo para cerrar',
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 12, bottom: 8),
                                  child: Center(
                                    child: Container(
                                      key: const Key('obsidian_sheet_drag_pill'),
                                      width: 38,
                                      height: 4.5,
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.28),
                                        borderRadius: BorderRadius.circular(AppRadii.pill),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            Flexible(
                              child: Padding(
                                padding: padding ?? EdgeInsets.zero,
                                child: Builder(builder: builder),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
    },
  );
}

/// Shows an obsidian confirmation dialog with:
/// - Frosted backdrop blur (`sigmaX: 6`, skipped when `disableAnimations` is true)
/// - `26px` obsidian gradient card + specular top rim
/// - `48px` circular semantic icon halo
/// - Accessible cancel + confirm CTAs (automatically stacking on narrow viewports)
Future<bool?> showObsidianConfirmDialog({
  required BuildContext context,
  required String title,
  required String message,
  String confirmLabel = 'Confirmar',
  String cancelLabel = 'Cancelar',
  IconData icon = Icons.help_outline_rounded,
  Color? accentColor,
  bool destructive = false,
  BrandTheme? scopedBrand,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
}) {
  final effectiveBrand = scopedBrand ?? BrandTheme.of(context);
  final disableAnimations = MediaQuery.disableAnimationsOf(context);
  final tone = accentColor ?? (destructive ? AppTheme.error : effectiveBrand.primary);

  return showGeneralDialog<bool>(
    context: context,
    useRootNavigator: useRootNavigator,
    barrierDismissible: barrierDismissible,
    barrierLabel: cancelLabel,
    barrierColor: Colors.black.withValues(alpha: 0.66),
    transitionDuration: disableAnimations ? Duration.zero : AppMotion.normal,
    pageBuilder: (dialogContext, _, __) {
      final confirmGradient = destructive
          ? const LinearGradient(
              colors: [Color(0xFFFF6B84), AppTheme.error],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            )
          : effectiveBrand.brandGradient;
      final confirmFg = destructive
          ? pickOnColor(AppTheme.error)
          : effectiveBrand.onBrandGradient;

      final Widget dialog = SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Material(
              color: Colors.transparent,
              child: Container(
                key: const Key('obsidian_confirm_dialog_card'),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF23233A),
                      AppTheme.card,
                      AppTheme.surface,
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.56),
                      blurRadius: 34,
                      offset: const Offset(0, 14),
                    ),
                    BoxShadow(
                      color: tone.withValues(alpha: 0.18),
                      blurRadius: 28,
                      spreadRadius: -6,
                    ),
                  ],
                ),
                child: CustomPaint(
                  foregroundPainter: _CardSpecularRimPainter(
                    radius: 26,
                    accentColor: tone,
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 48px circular semantic icon halo
                        Center(
                          child: Container(
                            width: 64,
                            height: 64,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  tone.withValues(alpha: 0.28),
                                  tone.withValues(alpha: 0.06),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                            child: Container(
                              key: const Key('obsidian_confirm_icon_halo'),
                              width: 48,
                              height: 48,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: tone.withValues(alpha: 0.16),
                                border: Border.all(
                                  color: tone.withValues(alpha: 0.45),
                                  width: 1.1,
                                ),
                              ),
                              child: Icon(icon, size: 24, color: tone),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontFamily: AppTheme.fontBody,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                            height: 1.25,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          message,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontFamily: AppTheme.fontBody,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w400,
                            height: 1.45,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 22),
                        LayoutBuilder(
                          builder: (ctx, constraints) {
                            final textScale =
                                MediaQuery.textScalerOf(ctx).scale(14) / 14.0;
                            final stackActions =
                                constraints.maxWidth < 260 || textScale >= 1.35;

                            final cancelBtn = Pressable(
                              onTap: () => Navigator.of(dialogContext).pop(false),
                              borderRadius: BorderRadius.circular(AppRadii.control),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 48),
                                child: Container(
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.surface.withValues(alpha: 0.9),
                                    borderRadius:
                                        BorderRadius.circular(AppRadii.control),
                                    border: Border.all(color: AppTheme.border),
                                  ),
                                  child: Text(
                                    cancelLabel,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: AppTheme.fontBody,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            );

                            final confirmBtn = Pressable(
                              onTap: () => Navigator.of(dialogContext).pop(true),
                              borderRadius: BorderRadius.circular(AppRadii.control),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 48),
                                child: Container(
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    gradient: confirmGradient,
                                    borderRadius:
                                        BorderRadius.circular(AppRadii.control),
                                    border: Border.all(
                                      color: Colors.white.withValues(alpha: 0.22),
                                      width: 0.9,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: tone.withValues(alpha: 0.34),
                                        blurRadius: 16,
                                        offset: const Offset(0, 6),
                                      ),
                                    ],
                                  ),
                                  child: Text(
                                    confirmLabel,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontBody,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: confirmFg,
                                    ),
                                  ),
                                ),
                              ),
                            );

                            if (stackActions) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  confirmBtn,
                                  const SizedBox(height: 10),
                                  cancelBtn,
                                ],
                              );
                            }

                            return Row(
                              children: [
                                Expanded(child: cancelBtn),
                                const SizedBox(width: 12),
                                Expanded(child: confirmBtn),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      );

      return Theme(
        data: _mergeBrandExtension(Theme.of(dialogContext), effectiveBrand),
        child: dialog,
      );
    },
    transitionBuilder: (ctx, animation, _, child) {
      if (disableAnimations || MediaQuery.disableAnimationsOf(ctx)) {
        return child;
      }
      final curved = animation.drive(CurveTween(curve: AppMotion.curveStandard));
      return AnimatedBuilder(
        animation: curved,
        builder: (_, inner) {
          final sigma = (6.0 * curved.value).clamp(0.0, 6.0);
          return BackdropFilter(
            filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
            child: FadeTransition(
              opacity: curved,
              child: Transform.scale(
                scale: 0.94 + 0.06 * curved.value,
                child: inner,
              ),
            ),
          );
        },
        child: child,
      );
    },
  );
}

class _SheetTopSpecularRimPainter extends CustomPainter {
  final double radius;
  final Color accentColor;

  const _SheetTopSpecularRimPainter({
    required this.radius,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    const stroke = 1.2;
    const inset = stroke / 2;
    final rrect = RRect.fromRectAndCorners(
      Rect.fromLTWH(
        inset,
        inset,
        math.max(0.0, size.width - stroke),
        math.max(0.0, size.height - inset),
      ),
      topLeft: Radius.circular(math.max(0.0, radius - inset)),
      topRight: Radius.circular(math.max(0.0, radius - inset)),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: 0.24),
          accentColor.withValues(alpha: 0.22),
          Colors.transparent,
        ],
        stops: const [0.0, 0.14, 0.45],
      ).createShader(Offset.zero & size);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_SheetTopSpecularRimPainter oldDelegate) =>
      oldDelegate.radius != radius || oldDelegate.accentColor != accentColor;
}

class _CardSpecularRimPainter extends CustomPainter {
  final double radius;
  final Color accentColor;

  const _CardSpecularRimPainter({
    required this.radius,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    const stroke = 1.15;
    const inset = stroke / 2;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        inset,
        inset,
        math.max(0.0, size.width - stroke),
        math.max(0.0, size.height - stroke),
      ),
      Radius.circular(math.max(0.0, radius - inset)),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: 0.22),
          accentColor.withValues(alpha: 0.26),
          Colors.white.withValues(alpha: 0.04),
        ],
        stops: const [0.0, 0.35, 1.0],
      ).createShader(Offset.zero & size);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_CardSpecularRimPainter oldDelegate) =>
      oldDelegate.radius != radius || oldDelegate.accentColor != accentColor;
}
