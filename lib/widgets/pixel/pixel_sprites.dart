import 'package:flutter/material.dart';

import '../../theme/pixel_theme.dart';

enum PixelSprite {
  coin,
  flame,
  key,
  hourglass,
  trophy,
  shield,
  scroll,
  chip,
  device,
  flask,
  abacus,
  globe,
  flag,
  crown,
  medal,
  compass,
  speakerOn,
  speakerOff,
  sun,
  moon,
  check,
  cross,
  studentAvatar,
  studentAvatarHead,
  teacherAvatar,
  teacherAvatarHead,
  tome,
  spark,
  upload,
  torch,
  chest,
  crystal,
  pencilSword,
  eraserShield,
}

/// Renders crisp, zero-antialias 12x12 / 16x16 pixel-art sprites via
/// [CustomPainter] so icons look identical across Windows, Web, iOS, and Android
/// without OS emoji fallbacks.
class PixelSpriteIcon extends StatelessWidget {
  const PixelSpriteIcon(
    this.sprite, {
    super.key,
    this.size = 24,
    this.silhouette = false,
    this.overrideColor,
  });

  final PixelSprite sprite;
  final double size;
  final bool silhouette;
  final Color? overrideColor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _PixelSpritePainter(
          grid: _gridFor(sprite),
          palette: _paletteFor(tokens),
          silhouetteColor: silhouette ? tokens.mutedInk.withValues(alpha: 0.4) : null,
          overrideColor: overrideColor,
        ),
      ),
    );
  }

  Map<String, Color> _paletteFor(PixelThemeTokens t) => {
        'K': t.ink, // theme-reactive outline / ink
        'X': const Color(0xFF1B1926), // fixed dark charcoal ink for character & item sprites
        'W': const Color(0xFFFFFDF5), // pure highlight white
        'G': t.gold, // gold
        'Y': const Color(0xFFFFE57F), // pale gold
        'L': const Color(0xFFFFEA3B), // bright sunny yellow
        'A': const Color(0xFFFF9F1C), // warm golden amber
        'H': const Color(0xFFD48F04), // deep gold facet
        'O': t.flame, // flame orange
        'R': const Color(0xFFE04F5F), // crimson red
        'M': const Color(0xFFB03240), // deep crimson shadow
        'E': t.success, // emerald green
        'B': const Color(0xFF2673DD), // heroic cobalt blue
        'Z': const Color(0xFF1A4E99), // deep cobalt shadow
        'C': const Color(0xFF4CC9F0), // cyan / glass
        'S': const Color(0xFFC8D1E0), // silver / steel
        'D': const Color(0xFF6E788C), // dark steel
        'P': const Color(0xFFF0C89B), // parchment / wood / skin
        'N': const Color(0xFF8D5524), // brown / handle
      };

  static List<String> _gridFor(PixelSprite sprite) {
    switch (sprite) {
      case PixelSprite.coin:
        return const [
          '....KKKK....',
          '..KKGGGGKK..',
          '.KGGYYYYGGK.',
          '.KGYKKKKYGK.',
          'KGYKW..KYGGK',
          'KGYK....KGGK',
          'KGYK....KGGK',
          'KGYKKKKKYGGK',
          '.KGGYYYYGGK.',
          '.KGGGGGGGGK.',
          '..KKGGGGKK..',
          '....KKKK....',
        ];
      case PixelSprite.flame:
        return const [
          '.....KK.....',
          '....KORK....',
          '...KOORK....',
          '..KOYYORK...',
          '.KOOYYOORK..',
          '.KOYWWYYORK.',
          'KOOYWWYYOORK',
          'KORYWWYYORRK',
          'KRRYYYYYRRRK',
          '.KRRRRRRRRK.',
          '..KKRRRRKK..',
          '....KKKK....',
        ];
      case PixelSprite.key:
        return const [
          '..KKKK......',
          '.KGGGGK.....',
          'KGGWWGGK....',
          'KGG..GGKKKKK',
          'KGGGGGGGGGGK',
          '.KGGGGKKKKGK',
          '..KKKK...KGK',
          '.........KGK',
          '.........KK.',
          '............',
          '............',
          '............',
        ];
      case PixelSprite.hourglass:
        return const [
          '.KKKKKKKKKK.',
          '.KNNNNNNNNK.',
          '..KCCCCCCK..',
          '..KCWWWWCK..',
          '...KCCCCK...',
          '....KYYK....',
          '....KYYK....',
          '...KCYYCK...',
          '..KCYYYYCK..',
          '..KYYYYYYK..',
          '.KNNNNNNNNK.',
          '.KKKKKKKKKK.',
        ];
      case PixelSprite.trophy:
        return const [
          '..KKKKKKKK..',
          'KKGGGGGGGGKK',
          'KGKGGYYGGKGK',
          'KGKGGGGGGKGK',
          '.KKGGGGGGKK.',
          '..KGGGGGGK..',
          '...KGGGGK...',
          '....KGGK....',
          '....KGGK....',
          '..KKGGGGKK..',
          '.KNNNNNNNNK.',
          '.KKKKKKKKKK.',
        ];
      case PixelSprite.shield:
        return const [
          '.KKKKKKKKKK.',
          'KBBBBBBBBBBK',
          'KBWBBBBBBWBK',
          'KBBBBGGBBBBK',
          'KBBBGYYGBBBK',
          'KBBBGYYGBBBK',
          'KBBBBGGBBBBK',
          '.KBBBBBBBBK.',
          '..KBBBBBBK..',
          '...KBBBBK...',
          '....KKKK....',
          '............',
        ];
      case PixelSprite.scroll:
        return const [
          '..KKKKKKKK..',
          '.KPPPPPPPPK.',
          'KPPWWWWWWPPK',
          '.KPKKKKKKPK.',
          '.KPWWWWWWPK.',
          '.KPKKKKKKPK.',
          '.KPWWWWWWPK.',
          '.KPKKKKPPPK.',
          '.KPPPPPPPPK.',
          'KPPWWWWWWPPK',
          '.KKKKKKKKKK.',
          '............',
        ];
      case PixelSprite.chip:
        return const [
          '...K.KK.K...',
          '..KKKKKKKK..',
          '.KDDDDDDDDK.',
          'KDDSSSSSSDDK',
          '.KDSBBBBSDK.',
          'KDSBGGGGGBDK',
          '.KDSBBBBSDK.',
          'KDDSSSSSSDDK',
          '.KDDDDDDDDK.',
          '..KKKKKKKK..',
          '...K.KK.K...',
          '............',
        ];
      case PixelSprite.device:
        return const [
          '...KKKKKK...',
          '..KDDDDDDK..',
          '..KDCCCCDK..',
          '..KDCWWCDK..',
          '..KDCCCCDK..',
          '..KDCCCCDK..',
          '..KDCCCCDK..',
          '..KDDDDDDK..',
          '..KDSSSSDK..',
          '..KDDDDDDK..',
          '...KKKKKK...',
          '............',
        ];
      case PixelSprite.flask:
        return const [
          '....KKKK....',
          '....KCCK....',
          '....KCCK....',
          '...KCCCCK...',
          '..KCCCCCCK..',
          '.KCCEEEECCK.',
          '.KCEEEEEECK.',
          'KCEEWEEEEECK',
          'KCEEEEEEEEEC',
          '.KEEEEEEEEK.',
          '..KKKKKKKK..',
          '............',
        ];
      case PixelSprite.abacus:
        return const [
          '.KKKKKKKKKK.',
          'KNNNNNNNNNNK',
          'KNKRRKKBBKNK',
          'KNNNNNNNNNNK',
          'KNKGGKKGGKNK',
          'KNNNNNNNNNNK',
          'KNKEEKKRRKNK',
          'KNNNNNNNNNNK',
          '.KKKKKKKKKK.',
          '............',
          '............',
          '............',
        ];
      case PixelSprite.globe:
        return const [
          '....KKKK....',
          '..KKBBBBKK..',
          '.KBBEEEEBBK.',
          'KBEEEEBBBBBK',
          'KBEEEBBEEEEK',
          'KBBBBBEEEEEK',
          'KBBBBEEEEBBK',
          '.KBEEBBBBBK.',
          '..KKBBBBKK..',
          '....KKKK....',
          '..KKKKKKKK..',
          '............',
        ];
      case PixelSprite.flag:
        return const [
          '..KK........',
          '..KRKKKK....',
          '..KRRRRRKK..',
          '..KRRRRRRRK.',
          '..KRRRRRKK..',
          '..KRKKKK....',
          '..KK........',
          '..KK........',
          '..KK........',
          '.KKKK.......',
          'KNNNNK......',
          '.KKKK.......',
        ];
      case PixelSprite.crown:
        return const [
          '............',
          '.K...KK...K.',
          'KGK.KGGK.KGK',
          'KGGKGGGGKGGK',
          'KGGGGGGGGGGK',
          'KGGRGBBGREKK',
          'KGGGGGGGGGGK',
          'KYYYYYYYYYYK',
          'KKKKKKKKKKKK',
          '............',
          '............',
          '............',
        ];
      case PixelSprite.medal:
        return const [
          '.KKK....KKK.',
          '.KBBK..KBBK.',
          '..KBBKKBBK..',
          '...KKKKKK...',
          '..KKGGGGKK..',
          '.KGGYYYYGGK.',
          '.KGYWWWWYGK.',
          '.KGGYYYYGGK.',
          '..KKGGGGKK..',
          '....KKKK....',
          '............',
          '............',
        ];
      case PixelSprite.compass:
        return const [
          '....KKKK....',
          '..KKSSSSKK..',
          '.KSSWWWWSSK.',
          'KSWWRRRRWWSK',
          'KSWRRWWBBWSK',
          'KSWWBBBBWWSK',
          'KSSWWWWWWSSK',
          '.KSSSSSSSSK.',
          '..KKSSSSKK..',
          '....KKKK....',
          '............',
          '............',
        ];
      case PixelSprite.speakerOn:
        return const [
          '......K.....',
          '....KKK..K..',
          '...KWWK.K.K.',
          '.KKKWWK...K.',
          'KWWWWWK.K.K.',
          'KWWWWWK.K..K',
          'KWWWWWK.K.K.',
          '.KKKWWK...K.',
          '...KWWK.K.K.',
          '....KKK..K..',
          '......K.....',
          '............',
        ];
      case PixelSprite.speakerOff:
        return const [
          '......K.....',
          '....KKK.....',
          '...KWWK.K.K.',
          '.KKKWWK..K..',
          'KWWWWWK.K.K.',
          'KWWWWWK.....',
          'KWWWWWK.....',
          '.KKKWWK.....',
          '...KWWK.....',
          '....KKK.....',
          '......K.....',
          '............',
        ];
      case PixelSprite.sun:
        return const [
          '.......G.......',
          '......GLG......',
          '..GG.......LG..',
          '..G.........L..',
          '.....AGGGG.....',
          '....AGLLLLL....',
          '.G..AGLLLLL..L.',
          'GG..AGLLLLL..LL',
          '.A..AGLLLLG..G.',
          '....AAGGGGG....',
          '.....AAAGG.....',
          '..A.........G..',
          '..AA.......GG..',
          '......AGG......',
          '.......A.......',
        ];
      case PixelSprite.moon:
        return const [
          '................',
          '......GLL.......',
          '....GLL.........',
          '...GLL..........',
          '..GGLL..........',
          '.AGGLL..........',
          '.AGGL...........',
          '.AGGL...........',
          '.AGGL.........L.',
          '.AGGLL........L.',
          '.AGGGLL......LL.',
          '..AAGGLLL..GLL..',
          '...AAGGLLLLLL...',
          '....AAGGGGGG....',
          '......AAAA......',
          '................',
        ];
      case PixelSprite.check:
        return const [
          '............',
          '.........KK.',
          '........KEEK',
          '.......KEEK.',
          '..KK..KEEK..',
          '.KEEKKEEK...',
          '.KEEEEEEK...',
          '..KEEEEK....',
          '...KEEK.....',
          '....KK......',
          '............',
          '............',
        ];
      case PixelSprite.cross:
        return const [
          '............',
          '.KK......KK.',
          'KRRK....KRRK',
          '.KRRK..KRRK.',
          '..KRRKKRRK..',
          '...KRRRRK...',
          '..KRRKKRRK..',
          '.KRRK..KRRK.',
          'KRRK....KRRK',
          '.KK......KK.',
          '............',
          '............',
        ];
      case PixelSprite.studentAvatar:
        // Big-head chubby pixel Knight A holding Wooden Pencil Sword + Eraser Shield.
        return const [
          '.....XXXXX......',
          '....XRRRRRX.....',
          '...XXXXXXXXX....',
          '..XSSWWWWWSSX...',
          '.XSSWWWWWWWSSX..',
          '.XSDXXXXXXXDSXX.',
          '.XSXXWXXXWXXSXDX',
          '.XSXXWXXXWXXSXPX',
          '.XSDXXXXXXXDSXLX',
          '..XXSSSSSSSXXXGX',
          '.XRRXBBBBBX.GGGX',
          '.XBBXBBGBBXXXNX.',
          '.XWWXZZZZZX..X..',
          '..XX.XDXDX......',
          '.....XX.XX......',
          '................',
        ];
      case PixelSprite.studentAvatarHead:
        // 15x15 symmetric head-only portrait for small UI icon slots.
        return const [
          '.....XXXXX.....',
          '....XRRRRRX....',
          '....XRRMRRX....',
          '...XXXXXXXXX...',
          '..XSSWWWWWSSX..',
          '.XSSWWWWWWWSSX.',
          '.XSSDDDDDDDSSX.',
          '.XSXXXXXXXXXSX.',
          '.XSXXWXXXWXXSX.',
          '.XSXXWXXXWXXSX.',
          '.XSXXXXXXXXXSX.',
          '.XSSDDDDDDDSSX.',
          '..XSSSSSSSSSX..',
          '...XDDDDDDDX...',
          '....XXXXXXX....',
        ];
      case PixelSprite.teacherAvatar:
        // Big-head chubby pixel Teacher Mage holding Spellbook + Cyan Crystal Staff.
        return const [
          '.....XXX.....X..',
          '....XBBBX...XCX.',
          '...XBBBBBX.XCWCX',
          '..XBBBBBBBX.XCX.',
          '..XGGGGGGGX..X..',
          '.XXBBBBBBBXXXNX.',
          'XBBBBBBBBBBBXNX.',
          '.XXXXXXXXXXXXNX.',
          '..XXLLXLLXX.XNX.',
          '..XXXXXXXXX.XNX.',
          'XWWXBBBBBX..XNX.',
          'XPPXBBGBBX..XNX.',
          '.XXXZZZZZX...X..',
          '....XDXDX.......',
          '....XX.XX.......',
          '................',
        ];
      case PixelSprite.teacherAvatarHead:
        // 15x15 symmetric head-only Teacher Mage portrait for small UI icon slots.
        return const [
          '......XXX......',
          '.....XBBBX.....',
          '....XBBBBBX....',
          '...XBBBBBBBX...',
          '..XBBBBBBBBBX..',
          '..XGGGGGGGGGX..',
          '.XXBBBBBBBBBXX.',
          'XBBBBBBBBBBBBBX',
          '.XXXXXXXXXXXXX.',
          '..XXXXXXXXXXX..',
          '..XXXLLXLLXXX..',
          '..XXXLLXLLXXX..',
          '..XXXXXXXXXXX..',
          '...XZZZZZZZX...',
          '....XXXXXXX....',
        ];
      case PixelSprite.tome:
        return const [
          '..KKKKKKKK..',
          '.KNNNNNNNNK.',
          '.KNBBBBBBBK.',
          '.KNBWWWWBBK.',
          '.KNBBGGBBBK.',
          '.KNBGYYGBBK.',
          '.KNBBGGBBBK.',
          '.KNBBBBBBBK.',
          '.KNNNNNNNNK.',
          '.KPPPPPPPPK.',
          '..KKKKKKKK..',
          '............',
        ];
      case PixelSprite.spark:
        return const [
          '.....KK.....',
          '....KGGK....',
          '....KYYK....',
          '...KGWWGK...',
          '.KKGWWWWGKK.',
          'KGGWWWWWWGGK',
          '.KKGWWWWGKK.',
          '...KGWWGK...',
          '....KYYK....',
          '....KGGK....',
          '.....KK.....',
          '............',
        ];
      case PixelSprite.upload:
        return const [
          '.....KK.....',
          '....KBBK....',
          '...KBBBBK...',
          '..KBBWWBBK..',
          '.KBBBBBBBBK.',
          '....KBBK....',
          '....KBBK....',
          '.KK.KBBK.KK.',
          '.KPKKKKKKPK.',
          '.KPPPPPPPPK.',
          '..KKKKKKKK..',
          '............',
        ];
      case PixelSprite.torch:
        return const [
          '.....LL.....',
          '....LGG.....',
          '...LGOGG....',
          '...GOOOG....',
          '....OAO.....',
          '...KSSSK....',
          '...KDDDK....',
          '....KNK.....',
          '....KNK.....',
          '....KNK.....',
          '....KKK.....',
          '............',
        ];
      case PixelSprite.chest:
        return const [
          '............',
          '..KKKKKKKK..',
          '.KPPPPPPPPK.',
          'KPPGGPPGGPPK',
          'KGGGGGGGGGGK',
          'KPPGGLLGGPPK',
          'KPPNNNNNNPPK',
          'KPPNNLLNNPPK',
          'KPPNNNNNNPPK',
          '.KNNNNNNNNK.',
          '..KKKKKKKK..',
          '............',
        ];
      case PixelSprite.crystal:
        return const [
          '.....KK.....',
          '....KCCK....',
          '...KCCWCK...',
          '..KCCWWCCK..',
          '..KCCWCCBK..',
          '.KCCCWCCBBK.',
          '.KCCCCBBBBK.',
          '..KCCBBBBK..',
          '...KCBBBK...',
          '....KBBK....',
          '.....KK.....',
          '............',
        ];
      case PixelSprite.pencilSword:
        // 15x15 symmetric vertical Wooden Pencil Sword.
        return const [
          '.......X.......',
          '......XDX......',
          '.....XPPPX.....',
          '....XPPPPPX....',
          '....XLGGHGX....',
          '....XLGGHGX....',
          '....XLGGHGX....',
          '....XLGGHGX....',
          '....XLGGHGX....',
          '..XXXLGGHGXXX..',
          '..XGGGGGGGGGX..',
          '..XXXXNNNXXXX..',
          '.....XNNNX.....',
          '.....XGGGX.....',
          '......XXX......',
        ];
      case PixelSprite.eraserShield:
        // 15x15 symmetric School Eraser Shield.
        return const [
          '...............',
          '...XXXXXXXXX...',
          '..XSSSSSSSSSX..',
          '.XSRRRRRRRRRSX.',
          '.XSRRRRRRRRMSX.',
          '.XSRRRRRRRRMSX.',
          '.XSGGGGGGGGGSX.',
          '.XSBBBBBBBBBDX.',
          '.XSBBBBBBBBBDX.',
          '.XSWWWWWWWWWDX.',
          '..XSWWWWWWWDX..',
          '...XSWWWWWDX...',
          '....XSWWWDX....',
          '.....XSSDX.....',
          '......XXX......',
        ];
    }
  }
}

class _PixelSpritePainter extends CustomPainter {
  _PixelSpritePainter({
    required this.grid,
    required this.palette,
    this.silhouetteColor,
    this.overrideColor,
  });

  final List<String> grid;
  final Map<String, Color> palette;
  final Color? silhouetteColor;
  final Color? overrideColor;

  @override
  void paint(Canvas canvas, Size size) {
    final rows = grid.length;
    final cols = grid.isEmpty ? 1 : grid.first.length;
    final cellW = size.width / cols;
    final cellH = size.height / rows;
    final paint = Paint()..isAntiAlias = false;

    for (var r = 0; r < rows; r++) {
      final line = grid[r];
      for (var c = 0; c < line.length; c++) {
        final ch = line[c];
        if (ch == '.') continue;
        final color = silhouetteColor ?? overrideColor ?? palette[ch];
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
  bool shouldRepaint(covariant _PixelSpritePainter oldDelegate) {
    return oldDelegate.grid != grid ||
        oldDelegate.silhouetteColor != silhouetteColor ||
        oldDelegate.overrideColor != overrideColor ||
        oldDelegate.palette != palette;
  }
}
