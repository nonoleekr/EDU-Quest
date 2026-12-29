import 'package:flutter/material.dart';

import '../../theme/pixel_theme.dart';
import 'pixel_panel.dart';

/// Stepped `4px` notched pixel plate following the vault's optical alignment
/// guide: `12px` leading icon inset, `8px` icon-to-label gap, and `14px`
/// horizontal padding on text-only ends.
class PixelBadge extends StatelessWidget {
  const PixelBadge({
    super.key,
    required this.label,
    this.leading,
    this.trailing,
    this.color,
    this.textColor,
    this.onTap,
    this.compact = false,
  });

  final String label;
  final Widget? leading;
  final Widget? trailing;
  final Color? color;
  final Color? textColor;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    final bg = color ?? tokens.gold;
    final fg = textColor ?? tokens.onGold;

    return PixelPanel(
      color: bg,
      shadowOffset: const Offset(2, 2),
      notch: 3,
      padding: EdgeInsets.only(
        left: leading != null ? 10 : 14,
        right: trailing != null ? 10 : 14,
        top: compact ? 4 : 6,
        bottom: compact ? 4 : 6,
      ),
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              label,
              style: PixelTheme.displayStyle(
                compact ? 11 : 12,
                color: fg,
                weight: FontWeight.w700,
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 6),
            trailing!,
          ],
        ],
      ),
    );
  }
}
