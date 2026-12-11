import 'package:flutter/material.dart';

import 'pixel/pixel_panel.dart';

/// Shared pixel-framed card wrapper so existing callers inherit the 16-bit RPG
/// border and hard drop shadow automatically.
class CustomCard extends StatelessWidget {
  const CustomCard({
    super.key,
    required this.child,
    this.color,
    this.elevation = 1,
    this.borderRadius = 12,
    this.padding = const EdgeInsets.all(16.0),
    this.margin = const EdgeInsets.symmetric(vertical: 6),
    this.onTap,
  });

  final Widget child;
  final Color? color;
  final double elevation;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shadow = elevation <= 0 ? Offset.zero : const Offset(4, 4);
    return PixelPanel(
      color: color,
      shadowOffset: shadow,
      padding: padding,
      margin: margin,
      onTap: onTap,
      child: child,
    );
  }
}
