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

/// 5-tier gamer Rank Crest card (Bronze -> Silver -> Gold -> Diamond -> Challenger)
/// rendered as mathematically symmetric 15x15 pixel-art emblems driven by level.
class PixelRankCrestCard extends StatelessWidget {
  const PixelRankCrestCard({
    super.key,
    required this.xp,
    this.compact = false,
  });

  final int xp;
  final bool compact;

  static int tierForXp(int xp) => GamificationService.levelForXp(xp).clamp(1, 5);

  static String labelForTier(int tier) => switch (tier) {
        1 => 'Bronze',
        2 => 'Silver',
        3 => 'Gold',
        4 => 'Diamond',
        _ => 'Challenger',
      };

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    final tier = tierForXp(xp);
    final tierLabel = labelForTier(tier);
    final crestSize = compact ? 44.0 : 56.0;

    return Semantics(
      label: 'Rank Crest, $tierLabel, Tier $tier of 5',
      child: Container(
        key: const Key('pixel_rank_crest_card'),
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
              width: crestSize,
              height: crestSize,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: tokens.isDark ? const Color(0xFF171717) : tokens.surface,
                border: Border.all(color: tokens.border, width: 1.5),
              ),
              child: CustomPaint(
                painter: _PixelRankCrestPainter(tier: tier),
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'RANK',
                  style: PixelTheme.displayStyle(9, color: tokens.mutedInk),
                ),
                const SizedBox(height: 2),
                Text(
                  tierLabel,
                  style: PixelTheme.displayStyle(
                    compact ? 11 : 12,
                    color: tokens.ink,
                    weight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Tier $tier/5',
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

class _PixelRankCrestPainter extends CustomPainter {
  const _PixelRankCrestPainter({required this.tier});

  final int tier;

  static const Map<String, Color> _palette = {
    'K': Color(0xFF1B1926), // dark outline
    'W': Color(0xFFFFFDF5), // highlight white
    'S': Color(0xFFD0D8E8), // silver
    'D': Color(0xFF7A859E), // silver shadow
    'B': Color(0xFF2673DD), // cobalt
    'G': Color(0xFFF2B705), // gold
    'L': Color(0xFFFFEA61), // sunlit gold
    'A': Color(0xFFC67B3A), // bronze mid
    'O': Color(0xFFE8A86B), // bronze light
    'N': Color(0xFF7A441E), // bronze dark
    'C': Color(0xFF4CD4FF), // diamond cyan
    'Q': Color(0xFFB8F2FF), // diamond sparkle
    'R': Color(0xFFE04F5F), // ruby gem
  };

  static List<String> _gridForTier(int tier) {
    switch (tier) {
      case 1:
        // Lv.1 Bronze (15x15 symmetric)
        return const [
          '...............',
          '....KKKKKKK....',
          '..KKOOOOOOOKK..',
          '.KOAAAAAAAAAOK.',
          '.KOAAOOOOOAAOK.',
          '.KOAONNNNNOAOK.',
          '.KOAONOOONOANK.',
          '.KOAONNNNNAANK.',
          '..KOAAAAAAANK..',
          '..KOAAAAAANNK..',
          '...KOAAAANNK...',
          '....KOAANNK....',
          '.....KOANK.....',
          '......KKK......',
          '.......K.......',
        ];
      case 2:
        // Lv.2 Silver (15x15 symmetric)
        return const [
          '.......K.......',
          '.....KKWKK.....',
          '..KKKSSWSSKKK..',
          '.KWSSSSSSSSSDK.',
          '..KKSSWWWSSKK..',
          '...KSSWDWSSK...',
          '...KSSWDWSSK...',
          '...KSSWSWSSK...',
          '...KSSSDDSSK...',
          '....KSSSDDK....',
          '....KSSSDDK....',
          '.....KSSDK.....',
          '......KDK......',
          '.......K.......',
          '...............',
        ];
      case 3:
        // Lv.3 Gold (15x15 symmetric)
        return const [
          '...K...K...K...',
          '...KLKLLLKLK...',
          '..KKKLLLLLKKK..',
          '.KLGGGGGGGGGGK.',
          '..KKGGLLLGGKK..',
          '...KGGLLLGGK...',
          '...KGGLRLGGK...',
          '...KGGLRLGGK...',
          '...KGGGGGGGK...',
          '....KGGGGAK....',
          '....KGGGGAK....',
          '.....KGGAK.....',
          '......KAK......',
          '.......K.......',
          '...............',
        ];
      case 4:
        // Lv.4 Diamond (15x15 symmetric)
        return const [
          '.......K.......',
          '......KQK......',
          '..KK.KQCQK.KK..',
          '.KQQKKCCCKKQQK.',
          '..KKQCCWCCQKK..',
          '...KCCWWWCCK...',
          '..KCCCQWQCCCK..',
          '..KCCCCWCCCCK..',
          '...KCCBBBCCK...',
          '....KCCBCCK....',
          '.....KCBCK.....',
          '......KBK......',
          '.......K.......',
          '...............',
          '...............',
        ];
      default:
        // Lv.5+ Challenger (15x15 symmetric)
        return const [
          '.K.....K.....K.',
          'KLK...KLK...KLK',
          'KLLKKKLLLKKKLLK',
          'KGGKLLQQQLLKGGK',
          '.KKGLQCCCQLGKK.',
          '..KGLCCWCCLGK..',
          '.KKGLCWWWCLGKK.',
          'KGGGLCCWCCLGGGK',
          '.KKGGCCBCCGGKK.',
          '...KGGCBCGGK...',
          '....KGGCGGK....',
          '.....KGGGK.....',
          '......KGK......',
          '.......K.......',
          '...............',
        ];
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final grid = _gridForTier(tier);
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
  bool shouldRepaint(covariant _PixelRankCrestPainter oldDelegate) {
    return oldDelegate.tier != tier;
  }
}
