import 'package:flutter/material.dart';

/// Centers and constrains screen content cleanly on wide desktop and tablet viewports
/// while staying edge-to-edge on mobile phones.
class ResponsiveContainer extends StatelessWidget {
  static const double dashboardMaxWidth = 1200;
  static const double narrowMaxWidth = 760;

  final Widget child;
  final double maxWidth;
  final EdgeInsetsGeometry? padding;
  final AlignmentGeometry alignment;

  const ResponsiveContainer({
    super.key,
    required this.child,
    this.maxWidth = dashboardMaxWidth,
    this.padding,
    this.alignment = Alignment.topCenter,
  });

  const ResponsiveContainer.dashboard({
    super.key,
    required this.child,
    this.padding,
    this.alignment = Alignment.topCenter,
  }) : maxWidth = dashboardMaxWidth;

  const ResponsiveContainer.narrow({
    super.key,
    required this.child,
    this.padding,
    this.alignment = Alignment.topCenter,
  }) : maxWidth = narrowMaxWidth;

  @override
  Widget build(BuildContext context) {
    Widget content = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    );
    if (padding != null) {
      content = Padding(padding: padding!, child: content);
    }
    return Align(alignment: alignment, child: content);
  }
}
