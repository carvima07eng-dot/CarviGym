import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../config/theme.dart';

/// Scales its child down slightly while pressed, fires a light haptic on tap,
/// and provides semantics, pointer cursor, radius-accurate hover/focus states,
/// and keyboard activation on desktop.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;
  final String? semanticLabel;
  final BorderRadiusGeometry? borderRadius;
  final BoxShape shape;
  final String? tooltip;
  final bool haptic;
  final bool showHoverOverlay;
  final bool showFocusRing;
  final Color? focusColor;
  final FocusNode? focusNode;
  final ValueChanged<bool>? onHoverChanged;
  final ValueChanged<bool>? onFocusChanged;

  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.96,
    this.semanticLabel,
    this.borderRadius,
    this.shape = BoxShape.rectangle,
    this.tooltip,
    this.haptic = true,
    this.showHoverOverlay = true,
    this.showFocusRing = true,
    this.focusColor,
    this.focusNode,
    this.onHoverChanged,
    this.onFocusChanged,
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  bool _hovered = false;
  bool _focused = false;

  @override
  void didUpdateWidget(covariant Pressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onTap == null && (_down || _hovered || _focused)) {
      final wasHovered = _hovered;
      final wasFocused = _focused;
      _down = false;
      _hovered = false;
      _focused = false;
      if (wasHovered || wasFocused) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (wasHovered && !_hovered) widget.onHoverChanged?.call(false);
          if (wasFocused && !_focused) widget.onFocusChanged?.call(false);
        });
      }
    }
  }

  void _setDown(bool v) {
    if (widget.onTap != null && _down != v) setState(() => _down = v);
  }

  void _setHovered(bool v) {
    final next = widget.onTap != null && v;
    if (_hovered != next) {
      setState(() => _hovered = next);
      widget.onHoverChanged?.call(next);
    }
  }

  void _setFocused(bool v) {
    final next = widget.onTap != null && v;
    if (_focused != next) {
      setState(() => _focused = next);
      widget.onFocusChanged?.call(next);
    }
  }

  void _trigger() {
    if (widget.onTap == null) return;
    if (widget.haptic) {
      AppTheme.tap();
    }
    widget.onTap!();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final animDuration =
        disableAnimations ? Duration.zero : const Duration(milliseconds: 120);
    final effectiveRadius = widget.borderRadius ?? BorderRadius.circular(12);
    final ringColor = widget.focusColor ?? BrandTheme.of(context).primary;

    Widget visualChild = widget.child;
    if (enabled && (widget.showHoverOverlay || widget.showFocusRing)) {
      final Color overlayColor;
      if (_hovered && widget.showHoverOverlay) {
        overlayColor = Colors.white.withValues(alpha: 0.05);
      } else if (_focused && widget.showFocusRing) {
        overlayColor = ringColor.withValues(alpha: 0.06);
      } else {
        overlayColor = Colors.transparent;
      }
      final overlayBorder = (_focused && widget.showFocusRing)
          ? Border.all(color: ringColor, width: 1.5)
          : Border.all(color: Colors.transparent, width: 1.5);

      visualChild = Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          widget.child,
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedContainer(
                duration: animDuration,
                curve: Curves.easeOut,
                decoration: BoxDecoration(
                  shape: widget.shape,
                  color: overlayColor,
                  borderRadius:
                      widget.shape == BoxShape.circle ? null : effectiveRadius,
                  border: overlayBorder,
                ),
              ),
            ),
          ),
        ],
      );
    }

    final scaleDuration = disableAnimations
        ? Duration.zero
        : (_down
            ? const Duration(milliseconds: 100)
            : const Duration(milliseconds: 220));

    Widget content = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => _setDown(true) : null,
      onTapUp: enabled ? (_) => _setDown(false) : null,
      onTapCancel: enabled ? () => _setDown(false) : null,
      onTap: enabled ? _trigger : null,
      child: AnimatedScale(
        scale: _down ? widget.pressedScale : 1.0,
        duration: scaleDuration,
        curve: _down ? Curves.easeOut : Curves.easeOutBack,
        child: visualChild,
      ),
    );

    if (enabled) {
      content = Semantics(
        button: true,
        enabled: true,
        label: widget.semanticLabel,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => _setHovered(true),
          onExit: (_) => _setHovered(false),
          child: FocusableActionDetector(
            focusNode: widget.focusNode,
            mouseCursor: SystemMouseCursors.click,
            onFocusChange: _setFocused,
            shortcuts: const {
              SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
              SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
            },
            actions: {
              ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
                _trigger();
                return null;
              }),
            },
            child: content,
          ),
        ),
      );
    } else if (widget.semanticLabel != null && widget.semanticLabel!.isNotEmpty) {
      content = Semantics(
        button: true,
        enabled: false,
        label: widget.semanticLabel,
        child: content,
      );
    }

    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      return Tooltip(message: widget.tooltip!, child: content);
    }
    return content;
  }
}
