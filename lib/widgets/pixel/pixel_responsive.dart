import 'package:flutter/material.dart';

import '../../theme/pixel_theme.dart';
import 'pixel_atmosphere.dart';

enum PixelBreakpoint { narrow, medium, wide }

PixelBreakpoint pixelBreakpointFor(double width) {
  if (width >= 1024) return PixelBreakpoint.wide;
  if (width >= 600) return PixelBreakpoint.medium;
  return PixelBreakpoint.narrow;
}

/// Centers content inside the vault's 12 / 8 / 4 responsive layout grid:
/// - Wide (>= 1024px): maxWidth 1120, outer margin 32
/// - Medium (600..1023px): outer margin 24
/// - Narrow (< 600px): outer margin 16
class PixelResponsiveContainer extends StatelessWidget {
  const PixelResponsiveContainer({
    super.key,
    required this.child,
    this.maxWidth = 1120,
    this.scrollable = true,
  });

  final Widget child;
  final double maxWidth;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final bp = pixelBreakpointFor(constraints.maxWidth);
        final margin = switch (bp) {
          PixelBreakpoint.wide => 32.0,
          PixelBreakpoint.medium => 24.0,
          PixelBreakpoint.narrow => 16.0,
        };

        final content = Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Padding(
              padding: EdgeInsets.all(margin),
              child: child,
            ),
          ),
        );

        final body = scrollable ? SingleChildScrollView(child: content) : content;
        return PixelCanvasBackdrop(child: body);
      },
    );
  }
}

/// Returns the grid column count for card grids (3 / 2 / 1).
int pixelGridColumns(double width, {int wideCols = 3, int mediumCols = 2}) {
  return switch (pixelBreakpointFor(width)) {
    PixelBreakpoint.wide => wideCols,
    PixelBreakpoint.medium => mediumCols,
    PixelBreakpoint.narrow => 1,
  };
}

/// Reusable empty-state / error pixel panel with explicit recovery action.
class PixelStateBanner extends StatelessWidget {
  const PixelStateBanner({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final Widget icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: tokens.surface,
              border: Border.all(color: tokens.border, width: 2),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                icon,
                const SizedBox(height: 12),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: PixelTheme.displayStyle(16, color: tokens.ink),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: PixelTheme.bodyStyle(14, color: tokens.mutedInk),
                ),
                if (action != null) ...[
                  const SizedBox(height: 16),
                  action!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
