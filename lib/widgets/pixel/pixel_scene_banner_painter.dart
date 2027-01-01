import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Hand-coded, zero-mixel 16-bit integer-grid pixel-art scene painter
/// (`288 x 36` logical pixels) for [PixelSceneBanner].
///
/// Precomputes horizontal run-length pixel spans once per theme mode so
/// repaints execute in < 1 ms with crisp nearest-neighbor square pixels and
/// zero image assets.
class PixelSceneBannerPainter extends CustomPainter {
  const PixelSceneBannerPainter({required this.isDark});

  final bool isDark;

  static const int gridWidth = 288;
  static const int gridHeight = 36;

  static List<_PixelRun>? _cachedDungeonRuns;
  static List<_PixelRun>? _cachedVillageRuns;

  static List<_PixelRun> get _dungeonRuns =>
      _cachedDungeonRuns ??= _compileRuns(_buildDungeonGrid());

  static List<_PixelRun> get _villageRuns =>
      _cachedVillageRuns ??= _compileRuns(_buildVillageGrid());

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final runs = isDark ? _dungeonRuns : _villageRuns;
    // Scale by height so all 36 vertical rows stay visible with zero vertical
    // clipping; widen if the container ever exceeds the 8:1 panorama width.
    final pixelSize = math.max(
      size.height / gridHeight,
      size.width / gridWidth,
    );
    final offsetX = (size.width - gridWidth * pixelSize) / 2.0;
    final offsetY = (size.height - gridHeight * pixelSize) / 2.0;

    final paint = Paint()
      ..style = PaintingStyle.fill
      ..isAntiAlias = false;

    // Slight +0.35 overlap avoids hairline subpixel seams on fractional DPRs.
    const seamPad = 0.35;
    for (final run in runs) {
      final left = offsetX + run.x * pixelSize;
      final right = offsetX + (run.x + run.length) * pixelSize;
      if (right < 0 || left > size.width) continue;
      paint.color = run.color;
      canvas.drawRect(
        Rect.fromLTWH(
          left,
          offsetY + run.y * pixelSize,
          run.length * pixelSize + seamPad,
          pixelSize + seamPad,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant PixelSceneBannerPainter oldDelegate) {
    return oldDelegate.isDark != isDark;
  }

  static List<_PixelRun> _compileRuns(List<List<Color>> grid) {
    final runs = <_PixelRun>[];
    for (var y = 0; y < grid.length; y++) {
      final row = grid[y];
      var x = 0;
      while (x < row.length) {
        final color = row[x];
        var len = 1;
        while (x + len < row.length && row[x + len] == color) {
          len++;
        }
        runs.add(_PixelRun(x: x, y: y, length: len, color: color));
        x += len;
      }
    }
    return runs;
  }

  static List<List<Color>> _newGrid(Color fill) => List<List<Color>>.generate(
        gridHeight,
        (_) => List<Color>.filled(gridWidth, fill),
      );

  static void _px(List<List<Color>> g, int x, int y, Color c) {
    if (y >= 0 && y < gridHeight && x >= 0 && x < gridWidth) {
      g[y][x] = c;
    }
  }

  static void _rect(
    List<List<Color>> g,
    int x,
    int y,
    int w,
    int h,
    Color c,
  ) {
    for (var j = y; j < y + h; j++) {
      for (var i = x; i < x + w; i++) {
        _px(g, i, j, c);
      }
    }
  }

  static void _stamp(
    List<List<Color>> g,
    int x0,
    int y0,
    List<String> lines,
    Map<String, Color> palette,
  ) {
    for (var dy = 0; dy < lines.length; dy++) {
      final line = lines[dy];
      for (var dx = 0; dx < line.length; dx++) {
        final ch = line[dx];
        if (ch == '.') continue;
        final color = palette[ch];
        if (color != null) {
          _px(g, x0 + dx, y0 + dy, color);
        }
      }
    }
  }

  // ===========================================================================
  // 1. DUNGEON HALL (288 x 36) — Dark Mode
  // ===========================================================================
  static List<List<Color>> _buildDungeonGrid() {
    const k = Color(0xFF16131F); // deep ink outline
    const m = Color(0xFF211D2E); // dark mortar
    const s0 = Color(0xFF2E2A3D); // dark brick
    const s1 = Color(0xFF3E3A50); // mid brick
    const s2 = Color(0xFF534E69); // light brick
    const s3 = Color(0xFF6E6987); // stone highlight
    // Stepped warm torchlit brick hues (authentic 16-bit lighting, no blur)
    const w0 = Color(0xFF46353E);
    const w1 = Color(0xFF5E4443);
    const w2 = Color(0xFF7B5849);
    // Floor flagstones
    const f0 = Color(0xFF232030);
    const f1 = Color(0xFF2C283B);
    const f2 = Color(0xFF38344A);
    // Fire / Torch
    const y = Color(0xFFFFF3A1);
    const gold = Color(0xFFFFBF36);
    const o = Color(0xFFEE6C2E);
    const a = Color(0xFFB83728);
    // Wood / Chest / Crate / Shelf
    const n0 = Color(0xFF4A2C1D);
    const n1 = Color(0xFF73462B);
    const n2 = Color(0xFF9C643C);
    const n3 = Color(0xFFC28858);
    // Red Banner
    const r0 = Color(0xFF6E1F2A);
    const r1 = Color(0xFFB52E3C);
    const r2 = Color(0xFFE04F5F);
    // Blue Banner & Crystal & Potion
    const b0 = Color(0xFF1B3A75);
    const b1 = Color(0xFF2673DD);
    const b2 = Color(0xFF58A6FF);
    const c0 = Color(0xFF2082B8);
    const c1 = Color(0xFF4CD4FF);
    const c2 = Color(0xFFC8F6FF);
    // Metal / Iron
    const i1 = Color(0xFF8E98B0);
    const i2 = Color(0xFFD0D8E8);

    final g = _newGrid(m);
    const ox = 48; // centers the 192px hero section inside the 288px panorama

    const torchXs = [20, ox + 22, ox + 70, ox + 122, ox + 170, 266];
    const torchY = 11;

    // 1. Ceiling stone arch trim (rows 0..4)
    _rect(g, 0, 0, gridWidth, 5, k);
    for (var bx = 0; bx < gridWidth; bx += 12) {
      _rect(g, bx + 1, 1, 10, 3, s1);
      _rect(g, bx + 1, 1, 10, 1, s2);
      _px(g, bx + 1, 1, s3);
    }
    _rect(g, 0, 4, gridWidth, 1, k);

    // 2. Staggered stone brick wall (rows 5..27) with stepped warm torchlight
    const wallTop = 5;
    const wallBot = 28;
    for (var rowIdx = 0; rowIdx < 5; rowIdx++) {
      final by = wallTop + rowIdx * 5;
      final bh = math.min(4, wallBot - by);
      if (bh <= 0) break;
      final offset = rowIdx.isOdd ? 6 : 0;
      for (var bx = -offset; bx < gridWidth; bx += 12) {
        final cx = bx + 6;
        final cy = by + 2;
        var minD = 999.0;
        for (final tx in torchXs) {
          final dx = (cx - tx).toDouble();
          final dy = (cy - torchY) * 1.4;
          final d = math.sqrt(dx * dx + dy * dy);
          if (d < minD) minD = d;
        }
        final hval = ((bx * 17 + rowIdx * 31) % 7 + 7) % 7;
        late Color topC;
        late Color midC;
        late Color botC;
        if (minD < 13) {
          topC = w2;
          midC = w1;
          botC = w0;
        } else if (minD < 21) {
          topC = hval < 2 ? s3 : w1;
          midC = w0;
          botC = s0;
        } else if (hval == 0) {
          topC = s1;
          midC = s0;
          botC = s0;
        } else if (hval == 1) {
          topC = s3;
          midC = s2;
          botC = s1;
        } else {
          topC = s2;
          midC = s1;
          botC = s0;
        }

        for (var dy = 0; dy < bh; dy++) {
          final rowY = by + dy;
          if (rowY < wallTop || rowY >= wallBot) continue;
          final c = dy == 0 ? topC : (dy == bh - 1 ? botC : midC);
          for (var dx = 0; dx < 11; dx++) {
            _px(g, bx + dx, rowY, c);
          }
        }
        if (hval == 3 && by + 1 < wallBot) {
          _px(g, bx + 4, by + 1, m);
        }
        if (hval == 5 && by < wallBot) {
          _px(g, bx + 1, by, minD >= 21 ? s3 : w2);
        }
      }
    }

    // Wall baseboard trim
    _rect(g, 0, 28, gridWidth, 1, k);

    // 3. Dungeon floor flagstones (rows 29..35)
    _rect(g, 0, 29, gridWidth, 7, f0);
    const floorRows = [29, 33];
    for (var ri = 0; ri < floorRows.length; ri++) {
      final fy = floorRows[ri];
      final off = ri == 1 ? 8 : 0;
      for (var fx = -off; fx < gridWidth; fx += 16) {
        _rect(g, fx + 1, fy, 14, 3, f1);
        _rect(g, fx + 1, fy, 14, 1, ri == 0 ? k : f2);
      }
    }
    for (final tx in torchXs) {
      _rect(g, tx - 5, 30, 11, 2, w0);
      _rect(g, tx - 3, 30, 7, 1, w1);
    }

    // 4. Stone pillars with arch corbels (every 50px)
    const pillarXs = [ox - 6, ox + 44, ox + 94, ox + 144, ox + 194];
    for (final px0 in pillarXs) {
      _rect(g, px0 - 3, 4, 12, 2, k);
      _rect(g, px0 - 2, 4, 10, 1, s2);
      _rect(g, px0 - 1, 5, 8, 3, k);
      _rect(g, px0, 6, 6, 1, s3);
      _rect(g, px0, 8, 6, 21, k);
      _rect(g, px0 + 1, 8, 4, 21, s1);
      _rect(g, px0 + 1, 8, 1, 21, s3);
      _rect(g, px0 + 2, 8, 1, 21, s2);
      _rect(g, px0 + 4, 8, 1, 21, s0);
      for (final bandY in const [13, 19, 24]) {
        _rect(g, px0 + 1, bandY, 4, 1, m);
      }
      _rect(g, px0 - 1, 28, 8, 3, k);
      _rect(g, px0, 29, 6, 1, s2);
      _px(g, px0, 29, s3);
    }

    // 5. Pixel Wall Torches
    const torchSprite = [
      '...G...',
      '..GOO..',
      '..GYO..',
      '.OGYYO.',
      '.OYYYO.',
      '..AOO..',
      '.KIIIK.',
      '..KIK..',
      '..KNK..',
      '..KNK..',
      '..KNK..',
      '...K...',
    ];
    const torchPal = {
      'K': k,
      'Y': y,
      'G': gold,
      'O': o,
      'A': a,
      'I': i1,
      'N': n1,
    };
    for (final tx in torchXs) {
      _stamp(g, tx - 3, 7, torchSprite, torchPal);
      _px(g, tx - 2, 6, gold);
      _px(g, tx + 2, 5, o);
    }

    // 6. Hanging Wall Banners (Crimson left, Royal Blue right)
    void drawBanner(int bx, Color c0b, Color c1b, Color c2b) {
      _rect(g, bx - 1, 7, 11, 2, k);
      _rect(g, bx, 7, 9, 1, gold);
      _px(g, bx, 7, y);
      const bLines = [
        'KKKKKKKKK',
        'K1222221K',
        'K12G2G21K',
        'K122G221K',
        'K12GGG21K',
        'K122G221K',
        'K1222221K',
        'K1222221K',
        'K0111110K',
        'K0111110K',
        '.K01110K.',
        '..K010K..',
        '...K0K...',
        '....K....',
      ];
      _stamp(g, bx, 8, bLines, {
        'K': k,
        '0': c0b,
        '1': c1b,
        '2': c2b,
        'G': gold,
      });
    }

    drawBanner(ox + 31, r0, r1, r2);
    drawBanner(ox + 152, b0, b1, b2);

    // 7. Potion Shelf
    const shelfLines = [
      '...K.....K....',
      '..KIK...KIK...',
      '..KRK...KBK...',
      '.KRRRK.KBBBK..',
      '.KRWRK.KBWBK..',
      '.KRRRK.KBBBK..',
      '..KKK...KKK...',
      'KKKKKKKKKKKKKK',
      'K333333333333K',
      'K111111111111K',
      '.KK........KK.',
      '.K0........K0.',
    ];
    _stamp(g, ox + 102, 11, shelfLines, {
      'K': k,
      'I': i2,
      'W': c2,
      'R': r2,
      'B': b2,
      '3': n3,
      '1': n1,
      '0': n0,
    });

    // 8. Treasure Chest
    const chestLines = [
      '..KKKKKKKKKK..',
      '.K33G3333G33K.',
      'K222G2222G222K',
      'KGGGGGGGGGGGGK',
      'K111GGYYGG111K',
      'K111G1GG1G111K',
      'K111G1111G111K',
      'K000G0000G000K',
      '.KKKKKKKKKKKK.',
    ];
    _stamp(g, ox + 52, 23, chestLines, {
      'K': k,
      '0': n0,
      '1': n1,
      '2': n2,
      '3': n3,
      'G': gold,
      'Y': y,
    });

    // 9. Glowing Blue Crystal Clusters
    const crystalLines = [
      '...K...',
      '..K2K..',
      '.K211K.',
      'KK110KK',
      'K11101K',
      'K01000K',
      '.KKKKK.',
    ];
    const crystalPal = {'K': k, '0': c0, '1': c1, '2': c2};
    _stamp(g, ox + 33, 25, crystalLines, crystalPal);
    _stamp(g, ox + 81, 25, crystalLines, crystalPal);
    _stamp(g, ox + 179, 25, crystalLines, crystalPal);

    // 10. Wooden Barrels (center + outer dungeon wings)
    const barrelLines = [
      '.KKKKKK.',
      'K233221K',
      'KIIIIIIK',
      'K232210K',
      'K232210K',
      'KIIIIIIK',
      'K122100K',
      '.KKKKKK.',
    ];
    const woodPal = {
      'K': k,
      '0': n0,
      '1': n1,
      '2': n2,
      '3': n3,
      'I': i1,
    };
    _stamp(g, 28, 24, barrelLines, woodPal);
    _stamp(g, ox + 105, 24, barrelLines, woodPal);
    _stamp(g, 253, 24, barrelLines, woodPal);

    // 11. Wooden Crates (center + outer dungeon wings)
    const crateLines = [
      'KKKKKKKKK',
      'K3333333K',
      'K3112113K',
      'K3121113K',
      'K3211123K',
      'K3111213K',
      'K3112113K',
      'K0000000K',
      'KKKKKKKKK',
    ];
    _stamp(g, 6, 23, crateLines, woodPal);
    _stamp(g, ox + 130, 23, crateLines, woodPal);
    _stamp(g, 271, 23, crateLines, woodPal);

    // 12. Golden Dungeon Chalice on stone pedestal
    const gobletLines = [
      '.KKKKKKK.',
      'KGYGGGGGK',
      'KGYGRGGGK',
      '.KGGGGGK.',
      '..KKGKK..',
      '...KGK...',
      '.KGGGGGK.',
      'KSSSSSSSK',
      'KSDDDDDDK',
      '.KKKKKKK.',
    ];
    _stamp(g, ox + 161, 22, gobletLines, {
      'K': k,
      'G': gold,
      'Y': y,
      'R': r2,
      'S': s2,
      'D': s0,
    });

    return g;
  }

  // ===========================================================================
  // 2. ACADEMY MEADOW (288 x 36) — Light Mode
  // ===========================================================================
  static List<List<Color>> _buildVillageGrid() {
    const k = Color(0xFF1B1926);
    // Stepped 3-band pixel sky
    const sky0 = Color(0xFF68B5F5);
    const sky1 = Color(0xFF8ECEFF);
    const sky2 = Color(0xFFBAE5FF);
    // Clouds
    const cw = Color(0xFFFFFDF5);
    const cs = Color(0xFFC5E1F8);
    // Rolling hills & meadow grass
    const h0 = Color(0xFF68AD82);
    const h1 = Color(0xFF85C491);
    const g0 = Color(0xFF3B7A43);
    const g1 = Color(0xFF56A352);
    const g2 = Color(0xFF7CC764);
    const g3 = Color(0xFFA7E07B);
    // Dirt path
    const d0 = Color(0xFFA87B4F);
    const d1 = Color(0xFFD4AA74);
    const d2 = Color(0xFFEBD09E);
    // Timber / Windmill wood
    const n0 = Color(0xFF593722);
    const n1 = Color(0xFF875634);
    const n2 = Color(0xFFB57B4C);
    const n3 = Color(0xFFDBA772);
    // Plaster & Stone
    const p0 = Color(0xFFD6C8AC);
    const p1 = Color(0xFFF5ECD7);
    const p2 = Color(0xFFFFFDF5);
    const st0 = Color(0xFF7A8294);
    const st1 = Color(0xFFA8B0C2);
    // Blue slate roof
    const b0 = Color(0xFF25467A);
    const b1 = Color(0xFF3A6BB3);
    const b2 = Color(0xFF6097E0);
    // Accents
    const r = Color(0xFFE04F5F);
    const y = Color(0xFFFFD24C);
    const w = Color(0xFFFFF8C4);

    final g = _newGrid(sky1);
    const ox = 48;

    // 1. Stepped 3-band sky
    _rect(g, 0, 0, gridWidth, 9, sky0);
    _rect(g, 0, 9, gridWidth, 8, sky1);
    _rect(g, 0, 17, gridWidth, 10, sky2);

    // 2. Chunky pixel clouds & distant birds
    const cloudLg = [
      '....WWWWWW......',
      '..WWWWWWWWWW....',
      '.WWWWWWWWWWWW...',
      'WWWWWWWWWWWWWW..',
      'SSWWWWWWWWWWSS..',
      '.SSSSSSSSSSSS...',
    ];
    const cloudSm = [
      '..WWWWW...',
      '.WWWWWWW..',
      'WWWWWWWWW.',
      '.SSSSSSS..',
    ];
    const cPal = {'W': cw, 'S': cs};
    _stamp(g, 12, 4, cloudSm, cPal);
    _stamp(g, ox + 6, 3, cloudSm, cPal);
    _stamp(g, ox + 92, 2, cloudLg, cPal);
    _stamp(g, ox + 168, 4, cloudSm, cPal);
    _stamp(g, 258, 3, cloudSm, cPal);

    for (final bird in const [(ox + 76, 6), (ox + 82, 8)]) {
      _px(g, bird.$1, bird.$2, b0);
      _px(g, bird.$1 + 1, bird.$2 + 1, b0);
      _px(g, bird.$1 + 2, bird.$2, b0);
    }

    // 3. Stepped distant rolling hills
    for (var x = 0; x < gridWidth; x++) {
      final wave = (((x + 18) % 56) - 28).abs() ~/ 6;
      final hy = 18 + wave;
      for (var rowY = hy; rowY < 28; rowY++) {
        _px(g, x, rowY, rowY == hy ? h1 : h0);
      }
    }

    // 4. Foreground meadow grass (rows 26..35)
    _rect(g, 0, 26, gridWidth, 1, g0);
    _rect(g, 0, 27, gridWidth, 9, g1);
    _rect(g, 0, 27, gridWidth, 2, g2);
    for (var gx = 3; gx < gridWidth; gx += 11) {
      _px(g, gx, 28, g3);
      _px(g, gx + 1, 27, g3);
      _px(g, (gx + 5) % gridWidth, 32, g2);
    }

    // 5. Footpath & cottage cobblestone apron
    _rect(g, 0, 32, gridWidth, 3, d1);
    _rect(g, 0, 32, gridWidth, 1, d2);
    _rect(g, 0, 34, gridWidth, 1, d0);
    _rect(g, ox + 49, 29, 6, 3, d1);
    _rect(g, ox + 50, 29, 4, 1, st1);
    _rect(g, ox + 50, 31, 4, 1, d2);

    // 6. Wooden picket fences (center meadow + outer garden wings)
    void drawFence(int xStart, int xEnd) {
      for (var fx = xStart; fx < xEnd; fx += 4) {
        _rect(g, fx, 23, 2, 5, n1);
        _px(g, fx, 23, n3);
        _px(g, fx + 1, 23, n2);
      }
      _rect(g, xStart - 1, 25, xEnd - xStart + 2, 1, n2);
      _rect(g, xStart - 1, 26, xEnd - xStart + 2, 1, n0);
    }

    drawFence(22, 46);
    drawFence(ox + 83, ox + 126);
    drawFence(242, 264);

    // 7. Varied Pixel Trees & Berry Bushes
    const oakTall = [
      '....KKKKKK....',
      '..KK333322KK..',
      '.K3333222221K.',
      'K333222222110K',
      'K322222111100K',
      '.K2222111000K.',
      'K222111100000K',
      '.K1110000000K.',
      '..KK000000KK..',
      '....KKNNKK....',
      '.....KNNK.....',
      '.....KNNK.....',
      '.....KNNK.....',
      '....KKNNKK....',
    ];
    const appleTree = [
      '...KKKKKKKK...',
      '.KK33322222KK.',
      'K333222211110K',
      'K322R2211R100K',
      'K222221111000K',
      '.K211R110000K.',
      '..KK000000KK..',
      '....KKNNKK....',
      '.....KNNK.....',
      '.....KNNK.....',
      '....KKNNKK....',
    ];
    const pineTree = [
      '.....KK.....',
      '....K32K....',
      '...K3321K...',
      '..K322210K..',
      '...K2210K...',
      '..K322110K..',
      '.K32211100K.',
      '..K211100K..',
      '.K22110000K.',
      'K2111000000K',
      '.KKKKNNKKKK.',
      '....KNNK....',
      '....KNNK....',
    ];
    const bushLines = [
      '..KKKKKK..',
      '.K332211K.',
      'K32R211R0K',
      'K11100000K',
      '.KKKKKKKK.',
    ];
    const treePal = {
      'K': k,
      '3': g3,
      '2': g2,
      '1': g1,
      '0': g0,
      'N': n1,
      'R': r,
    };
    _stamp(g, 6, 16, pineTree, treePal);
    _stamp(g, 31, 24, bushLines, treePal);
    _stamp(g, ox + 17, 15, oakTall, treePal);
    _stamp(g, ox + 70, 18, appleTree, treePal);
    _stamp(g, ox + 102, 24, bushLines, treePal);
    _stamp(g, ox + 157, 16, pineTree, treePal);
    _stamp(g, ox + 172, 17, oakTall, treePal);
    _stamp(g, 248, 24, bushLines, treePal);
    _stamp(g, 267, 16, pineTree, treePal);

    // 8. Half-Timber Blue-Roof Academy Cottage
    _rect(g, ox + 41, 6, 5, 6, k);
    _rect(g, ox + 42, 7, 3, 4, st1);
    _px(g, ox + 42, 7, p2);
    _px(g, ox + 43, 4, cw);
    _px(g, ox + 44, 3, cw);
    _px(g, ox + 45, 2, cs);

    const roofTop = 8;
    const roofH = 9;
    for (var ry = 0; ry < roofH; ry++) {
      final xl = ox + 43 - ry;
      final xr = ox + 60 + ry;
      _px(g, xl - 1, roofTop + ry, k);
      _px(g, xr + 1, roofTop + ry, k);
      for (var rx = xl; rx <= xr; rx++) {
        late Color c;
        if (ry == 0) {
          c = k;
        } else if (ry == 1) {
          c = b2;
        } else if ((rx + ry * 2) % 4 == 0) {
          c = b0;
        } else if (ry.isEven) {
          c = b1;
        } else {
          c = rx % 3 == 0 ? b2 : b1;
        }
        _px(g, rx, roofTop + ry, c);
      }
    }
    _rect(g, ox + 34, 17, 36, 1, k);

    // Cottage walls + timber beams + stone base
    _rect(g, ox + 36, 18, 32, 11, k);
    _rect(g, ox + 37, 18, 30, 9, p1);
    _rect(g, ox + 37, 18, 30, 1, p0);
    for (final tx in const [ox + 37, ox + 47, ox + 56, ox + 66]) {
      _rect(g, tx, 18, 1, 9, n1);
    }
    _rect(g, ox + 37, 22, 30, 1, n1);
    _rect(g, ox + 37, 27, 30, 2, st0);
    for (var sx = ox + 38; sx < ox + 66; sx += 4) {
      _rect(g, sx, 27, 3, 1, st1);
    }

    // Cottage door
    _rect(g, ox + 49, 21, 6, 8, k);
    _rect(g, ox + 50, 22, 4, 6, n1);
    _rect(g, ox + 50, 22, 1, 6, n2);
    _px(g, ox + 53, 25, y);

    // Windows & flowerboxes
    for (final wx in const [ox + 40, ox + 59]) {
      _rect(g, wx, 20, 5, 5, k);
      _rect(g, wx + 1, 21, 3, 3, w);
      _px(g, wx + 2, 21, n1);
      _px(g, wx + 2, 22, n1);
      _px(g, wx + 1, 22, n1);
      _px(g, wx + 3, 22, n1);
      _rect(g, wx, 25, 5, 1, n0);
      _px(g, wx + 1, 24, r);
      _px(g, wx + 3, 24, y);
    }

    // 9. Pixel Windmill
    for (var wy = 10; wy < 28; wy++) {
      final inset = math.max(0, (22 - wy) ~/ 4);
      final xl = ox + 134 + inset;
      final xr = ox + 147 - inset;
      _px(g, xl - 1, wy, k);
      _px(g, xr + 1, wy, k);
      for (var wx = xl; wx <= xr; wx++) {
        late Color c;
        if (wy >= 24) {
          c = (wx + wy) % 3 != 0 ? st1 : st0;
        } else {
          c = wx < (xl + xr) ~/ 2 ? n2 : n1;
          if (wy % 3 == 0) {
            c = wx == xr ? n0 : n1;
          }
        }
        _px(g, wx, wy, c);
      }
    }
    for (var ry = 0; ry < 4; ry++) {
      final xl = ox + 137 + ry;
      final xr = ox + 144 - ry;
      _rect(g, xl - 1, 10 - ry, xr - xl + 3, 1, k);
      _rect(g, xl, 10 - ry, xr - xl + 1, 1, ry < 2 ? b1 : b2);
    }
    _rect(g, ox + 139, 24, 4, 5, k);
    _rect(g, ox + 140, 25, 2, 3, n0);
    _rect(g, ox + 140, 15, 2, 3, k);
    _px(g, ox + 140, 16, w);
    _px(g, ox + 141, 16, w);

    // Windmill diagonal sails
    const hx = ox + 141;
    const hy = 12;
    for (var d = 1; d < 9; d++) {
      for (final pt in [
        (hx - d, hy - d),
        (hx + d, hy + d),
        (hx + d, hy - d),
        (hx - d, hy + d),
      ]) {
        _px(g, pt.$1, pt.$2, k);
        _px(g, pt.$1, pt.$2 - 1, n2);
      }
      if (d >= 3) {
        _px(g, hx - d + 1, hy - d, p2);
        _px(g, hx - d + 2, hy - d, p1);
        _px(g, hx + d - 1, hy + d, p2);
        _px(g, hx + d - 2, hy + d, p1);
        _px(g, hx + d, hy - d + 1, p2);
        _px(g, hx + d, hy - d + 2, p1);
        _px(g, hx - d, hy + d - 1, p2);
        _px(g, hx - d, hy + d - 2, p1);
      }
    }
    _rect(g, hx - 1, hy - 1, 3, 3, k);
    _px(g, hx, hy, y);

    // 10. Meadow wildflowers
    const flowers = [
      (16, 29, y),
      (40, 30, r),
      (ox + 8, 29, y),
      (ox + 12, 31, r),
      (ox + 29, 30, p2),
      (ox + 89, 29, y),
      (ox + 96, 30, r),
      (ox + 113, 29, p2),
      (ox + 122, 30, y),
      (ox + 151, 30, r),
      (ox + 175, 29, y),
      (ox + 183, 31, p2),
      (256, 30, y),
      (278, 29, r),
    ];
    for (final fl in flowers) {
      _px(g, fl.$1, fl.$2, fl.$3);
    }

    return g;
  }
}

class _PixelRun {
  const _PixelRun({
    required this.x,
    required this.y,
    required this.length,
    required this.color,
  });

  final int x;
  final int y;
  final int length;
  final Color color;
}
