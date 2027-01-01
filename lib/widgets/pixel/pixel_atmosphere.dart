import 'package:flutter/material.dart';

import '../../services/gamification_service.dart';
import '../../theme/pixel_theme.dart';
import 'pixel_sprites.dart';

/// Subtle procedural background canvas texture:
/// - Dark Mode ("Dungeon Night"): staggered low-contrast stone flagstone lines
/// - Light Mode ("Daylight Scroll"): faint cozy parchment/meadow pixel weave
class PixelCanvasBackdrop extends StatelessWidget {
  const PixelCanvasBackdrop({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _PixelCanvasPatternPainter(
                  isDark: tokens.isDark,
                  lineColor: tokens.isDark
                      ? Colors.white.withValues(alpha: 0.032)
                      : tokens.ink.withValues(alpha: 0.035),
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _PixelCanvasPatternPainter extends CustomPainter {
  const _PixelCanvasPatternPainter({
    required this.isDark,
    required this.lineColor,
  });

  final bool isDark;
  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = false;

    if (isDark) {
      // Staggered stone-dungeon flagstone brick mortar grid (64x32 tiles).
      const tileW = 64.0;
      const tileH = 32.0;
      const mortar = 2.0;
      var row = 0;
      for (var y = 0.0; y < size.height; y += tileH) {
        canvas.drawRect(Rect.fromLTWH(0, y, size.width, mortar), paint);
        final offsetX = (row % 2 == 0) ? 0.0 : tileW / 2;
        for (var x = offsetX; x < size.width; x += tileW) {
          canvas.drawRect(Rect.fromLTWH(x, y, mortar, tileH), paint);
        }
        row++;
      }
    } else {
      // Subtle pixel parchment/meadow dot weave (24x24 grid).
      const step = 24.0;
      for (var y = 12.0; y < size.height; y += step) {
        for (var x = 12.0; x < size.width; x += step) {
          canvas.drawRect(Rect.fromLTWH(x, y, 2, 2), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PixelCanvasPatternPainter oldDelegate) {
    return oldDelegate.isDark != isDark || oldDelegate.lineColor != lineColor;
  }
}

/// Wide atmospheric 16-bit pixel-art scene banner that switches automatically
/// between Dungeon Night (torchlit stone corridor) in Dark Mode and
/// Daylight Scroll (cozy pixel village meadow) in Light Mode.
class PixelSceneBanner extends StatelessWidget {
  const PixelSceneBanner({
    super.key,
    this.desktopHeight = 132,
    this.mobileHeight = 86,
    this.showLocationTag = true,
  });

  static const String dungeonAsset = 'assets/images/banner_dungeon.jpg';
  static const String villageAsset = 'assets/images/banner_village.jpg';

  final double desktopHeight;
  final double mobileHeight;
  final bool showLocationTag;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    final assetPath = tokens.isDark ? dungeonAsset : villageAsset;
    final locationLabel = tokens.isDark ? 'Dungeon Hall' : 'Academy Meadow';
    final locationSprite = tokens.isDark ? PixelSprite.torch : PixelSprite.compass;

    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 600;
          final height = isWide ? desktopHeight : mobileHeight;

          return Padding(
            padding: const EdgeInsets.only(right: 4, bottom: 4),
            child: Container(
              key: const Key('pixel_scene_banner'),
              height: height,
              decoration: BoxDecoration(
                color: tokens.surface,
                border: Border.all(color: tokens.border, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: tokens.shadow,
                    offset: const Offset(4, 4),
                    blurRadius: 0,
                  ),
                ],
              ),
              child: ClipRect(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.asset(
                      assetPath,
                      fit: BoxFit.cover,
                      alignment: Alignment.center,
                      filterQuality: FilterQuality.none,
                      errorBuilder: (_, _, _) => Container(
                        color: tokens.isDark
                            ? const Color(0xFF1A1A1A)
                            : const Color(0xFF8CC97E),
                      ),
                    ),
                    // Subtle bottom scrim so location badge stays crisp without washing out the art.
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 36,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: tokens.isDark ? 0.55 : 0.35),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (showLocationTag)
                      Positioned(
                        left: 10,
                        bottom: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: tokens.isDark
                                ? const Color(0xDD121212)
                                : const Color(0xE6FFFDF5),
                            border: Border.all(color: tokens.border, width: 1.5),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              PixelSpriteIcon(locationSprite, size: 14),
                              const SizedBox(width: 6),
                              Text(
                                locationLabel,
                                style: PixelTheme.displayStyle(
                                  10,
                                  color: tokens.ink,
                                  weight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 5-stage procedural 16-bit pixel XP Tree (Sprout -> Sapling -> Young Oak ->
/// Great Oak -> Golden Oak) driven by the learner's current level.
class PixelXpTreeCard extends StatelessWidget {
  const PixelXpTreeCard({
    super.key,
    required this.xp,
    this.compact = false,
  });

  final int xp;
  final bool compact;

  static int stageForXp(int xp) => GamificationService.levelForXp(xp).clamp(1, 5);

  static String labelForStage(int stage) => switch (stage) {
        1 => 'Sprout',
        2 => 'Sapling',
        3 => 'Young Oak',
        4 => 'Great Oak',
        _ => 'Golden Oak',
      };

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    final stage = stageForXp(xp);
    final stageLabel = labelForStage(stage);
    final treeSize = compact ? 44.0 : 56.0;

    return Semantics(
      label: 'XP Tree, Stage $stage of 5, $stageLabel',
      child: Container(
        key: const Key('pixel_xp_tree_card'),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : 14,
          vertical: compact ? 8 : 10,
        ),
        decoration: BoxDecoration(
          color: tokens.surfaceAlt,
          border: Border.all(color: tokens.border, width: 2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: treeSize,
              height: treeSize,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: tokens.isDark ? const Color(0xFF171717) : const Color(0xFFE7F2DB),
                border: Border.all(color: tokens.border, width: 1.5),
              ),
              child: CustomPaint(
                painter: _PixelXpTreePainter(stage: stage, isDark: tokens.isDark),
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'XP TREE',
                  style: PixelTheme.displayStyle(9, color: tokens.mutedInk),
                ),
                const SizedBox(height: 2),
                Text(
                  stageLabel,
                  style: PixelTheme.displayStyle(
                    compact ? 11 : 12,
                    color: tokens.ink,
                    weight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Stage $stage/5',
                  style: PixelTheme.bodyStyle(11, color: tokens.mutedInk),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PixelXpTreePainter extends CustomPainter {
  const _PixelXpTreePainter({
    required this.stage,
    required this.isDark,
  });

  final int stage;
  final bool isDark;

  static const Map<String, Color> _palette = {
    'O': Color(0xFF1E2918), // crisp dark green-brown outline
    'D': Color(0xFF2D6A35), // deep leaf green
    'G': Color(0xFF499E46), // mid leaf green
    'L': Color(0xFF82D15A), // sunlit highlight leaf
    'T': Color(0xFF7B4B2A), // trunk brown
    'B': Color(0xFF543018), // dark bark shadow
    'S': Color(0xFF8A623C), // soil mound
    'M': Color(0xFF5A8F3D), // grass base
    'F': Color(0xFFE05246), // red fruit
    'Y': Color(0xFFFFD147), // golden fruit / blossom
  };

  static List<String> _gridForStage(int stage) {
    switch (stage) {
      case 1:
        // Stage 1: Sprout
        return const [
          '................',
          '................',
          '................',
          '................',
          '................',
          '................',
          '................',
          '................',
          '.....OO..OO.....',
          '....OLGOOGLO....',
          '.....OOGGOO.....',
          '.......OO.......',
          '......OGGO......',
          '.....OSSSSO.....',
          '...OOMMMMMMOO...',
          '................',
        ];
      case 2:
        // Stage 2: Sapling
        return const [
          '................',
          '................',
          '................',
          '................',
          '......OOOO......',
          '....OOLGGLOO....',
          '...OLGGGGGDLO...',
          '...OGGGGGGGDO...',
          '....ODGGGGDO....',
          '.....OODDOO.....',
          '......OTBO......',
          '......OTBO......',
          '.....OOTBOO.....',
          '....OSSSSSSO....',
          '..OOMMMMMMMMOO..',
          '................',
        ];
      case 3:
        // Stage 3: Young Oak
        return const [
          '................',
          '................',
          '.....OOOOOO.....',
          '...OOLGGGGLOO...',
          '..OLGGGGGGLGGO..',
          '..OGGGGGGGGGDO..',
          '..OGGGGDGGGGDO..',
          '...ODGGGGGGDO...',
          '....OODDDDOO....',
          '......OTBO......',
          '......OTBO......',
          '......OTBO......',
          '.....OOTBBO.....',
          '....OSSSSSSO....',
          '..OOMMMMMMMMOO..',
          '................',
        ];
      case 4:
        // Stage 4: Great Oak
        return const [
          '................',
          '....OOOOOOOO....',
          '..OOLGGGGGGGOO..',
          '.OLGGGLGGGGGGDO.',
          '.OGGGGGGGGGGGDO.',
          'OLGGGGGGGGGGGDGO',
          'OGGGGGDGGGGGGGDO',
          '.ODGGGGGGGGGGDO.',
          '..OODDDDDDDDOO..',
          '.....OOTBBO.....',
          '......OTBO......',
          '......OTBO......',
          '.....OOTBBO.....',
          '...OOBSSSSBOO...',
          '.OOMMMMMMMMMMOO.',
          '................',
        ];
      default:
        // Stage 5: Golden Oak (fruit & blossoms)
        return const [
          '....OOOOOOOO....',
          '..OOLGGYGGGGOO..',
          '.OLGGGLGGGGGGDO.',
          '.OGGYGGGGGFGGDO.',
          'OLGGGGGGYGGGGDGO',
          'OGGGFGGGGGGGGYDO',
          'OGGGGGDGGGFGGGDO',
          '.ODGGYGGGGGGYDO.',
          '..OODDDDDDDDOO..',
          '.....OOTBBO.....',
          '......OTBO......',
          '......OTBO......',
          '.....OOTBBO.....',
          '...OOBSSSSBOO...',
          '.OOMMMMMMMMMMOO.',
          '................',
        ];
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final grid = _gridForStage(stage);
    final rows = grid.length;
    final cols = grid.first.length;
    final cellW = size.width / cols;
    final cellH = size.height / rows;
    final paint = Paint()..isAntiAlias = false;

    for (var r = 0; r < rows; r++) {
      final line = grid[r];
      for (var c = 0; c < line.length; c++) {
        final ch = line[c];
        if (ch == '.') continue;
        final color = _palette[ch];
        if (color == null) continue;
        paint.color = color;
        canvas.drawRect(
          Rect.fromLTWH(c * cellW, r * cellH, cellW + 0.35, cellH + 0.35),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PixelXpTreePainter oldDelegate) {
    return oldDelegate.stage != stage || oldDelegate.isDark != isDark;
  }
}
