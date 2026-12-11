import 'package:flutter/material.dart';

import '../../theme/pixel_theme.dart';

/// Stepped-corner 16-bit RPG panel with crisp `2px` ink border and hard
/// offset drop shadow (`Offset(4, 4)` with zero blur).
class PixelPanel extends StatelessWidget {
  const PixelPanel({
    super.key,
    required this.child,
    this.color,
    this.borderColor,
    this.shadowColor,
    this.shadowOffset = const Offset(4, 4),
    this.borderWidth = 2,
    this.notch = 4,
    this.padding = const EdgeInsets.all(16),
    this.margin = EdgeInsets.zero,
    this.onTap,
  });

  final Widget child;
  final Color? color;
  final Color? borderColor;
  final Color? shadowColor;
  final Offset shadowOffset;
  final double borderWidth;
  final double notch;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    final bg = color ?? tokens.surface;
    final effectiveBg = Color.alphaBlend(bg, tokens.surface);
    final border = borderColor ?? tokens.border;
    final shadow = shadowColor ?? tokens.shadow;

    final body = CustomPaint(
      painter: _PixelFramePainter(
        fillColor: effectiveBg,
        borderColor: border,
        shadowColor: shadow,
        shadowOffset: shadowOffset,
        borderWidth: borderWidth,
        notch: notch,
      ),
      child: Padding(
        padding: padding,
        child: child,
      ),
    );

    final interactive = onTap == null
        ? body
        : Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              splashColor: tokens.primary.withValues(alpha: 0.12),
              highlightColor: tokens.gold.withValues(alpha: 0.12),
              child: body,
            ),
          );

    return Padding(
      padding: margin.add(EdgeInsets.only(right: shadowOffset.dx, bottom: shadowOffset.dy)),
      child: interactive,
    );
  }
}

class _PixelFramePainter extends CustomPainter {
  _PixelFramePainter({
    required this.fillColor,
    required this.borderColor,
    required this.shadowColor,
    required this.shadowOffset,
    required this.borderWidth,
    required this.notch,
  });

  final Color fillColor;
  final Color borderColor;
  final Color shadowColor;
  final Offset shadowOffset;
  final double borderWidth;
  final double notch;

  Path _steppedPath(Rect rect, double n) {
    final l = rect.left;
    final t = rect.top;
    final r = rect.right;
    final b = rect.bottom;
    if (n <= 0) {
      return Path()..addRect(rect);
    }
    return Path()
      ..moveTo(l + n, t)
      ..lineTo(r - n, t)
      ..lineTo(r - n, t + n)
      ..lineTo(r, t + n)
      ..lineTo(r, b - n)
      ..lineTo(r - n, b - n)
      ..lineTo(r - n, b)
      ..lineTo(l + n, b)
      ..lineTo(l + n, b - n)
      ..lineTo(l, b - n)
      ..lineTo(l, t + n)
      ..lineTo(l + n, t + n)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (shadowOffset != Offset.zero) {
      final shadowPath = _steppedPath(rect.shift(shadowOffset), notch);
      canvas.drawPath(
        shadowPath,
        Paint()
          ..color = shadowColor
          ..style = PaintingStyle.fill
          ..isAntiAlias = false,
      );
    }

    final bodyPath = _steppedPath(rect, notch);
    canvas.drawPath(
      bodyPath,
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill
        ..isAntiAlias = false,
    );

    canvas.drawPath(
      bodyPath,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = borderWidth
        ..isAntiAlias = false,
    );
  }

  @override
  bool shouldRepaint(covariant _PixelFramePainter oldDelegate) {
    return oldDelegate.fillColor != fillColor ||
        oldDelegate.borderColor != borderColor ||
        oldDelegate.shadowColor != shadowColor ||
        oldDelegate.shadowOffset != shadowOffset ||
        oldDelegate.borderWidth != borderWidth ||
        oldDelegate.notch != notch;
  }
}
