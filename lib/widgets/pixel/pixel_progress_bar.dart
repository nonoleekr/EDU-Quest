import 'package:flutter/material.dart';

import '../../theme/pixel_theme.dart';

/// Segmented RPG meter bar (`8px`-wide blocks with `2px` gaps inside a `2px`
/// ink frame) used for XP bars, quiz progress, and teacher accuracy analytics.
class PixelProgressBar extends StatelessWidget {
  const PixelProgressBar({
    super.key,
    required this.value,
    this.fillColor,
    this.trackColor,
    this.height = 16,
    this.segments = 16,
  });

  final double value;
  final Color? fillColor;
  final Color? trackColor;
  final double height;
  final int segments;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    final clamped = value.clamp(0.0, 1.0);
    final activeCount = (clamped * segments).round().clamp(0, segments);
    final fill = fillColor ?? tokens.primary;
    final track = trackColor ?? tokens.surfaceAlt;

    return Container(
      height: height,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border.all(color: tokens.border, width: 2),
      ),
      child: Row(
        children: [
          for (var i = 0; i < segments; i++) ...[
            Expanded(
              child: Container(
                color: i < activeCount ? fill : track,
              ),
            ),
            if (i < segments - 1) const SizedBox(width: 2),
          ],
        ],
      ),
    );
  }
}
