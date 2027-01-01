import 'package:eduquest/data/repositories/auth_repository.dart';
import 'package:eduquest/providers/live_room_providers.dart';
import 'package:eduquest/providers/repository_providers.dart';
import 'package:eduquest/theme/pixel_theme.dart';
import 'package:eduquest/views/game_night/game_night_hub_view.dart';
import 'package:eduquest/widgets/pixel/pixel_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PixelButton layout stability', () {
    testWidgets('keeps identical outer size across default, pressed, focused, and disabled states',
        (tester) async {
      var enabled = true;
      late StateSetter outerSetState;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: PixelTheme.light(),
            home: StatefulBuilder(
              builder: (context, setState) {
                outerSetState = setState;
                return Scaffold(
                  body: Center(
                    child: PixelButton(
                      key: const Key('stable_btn'),
                      label: 'Mixed Chaos',
                      compact: true,
                      variant: PixelButtonVariant.gold,
                      onPressed: enabled ? () {} : null,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final btnFinder = find.byKey(const Key('stable_btn'));
      final defaultSize = tester.getSize(btnFinder);

      // 1. Pressed state (pointer down, before release) must not shrink or grow.
      final gesture = await tester.startGesture(tester.getCenter(btnFinder));
      await tester.pump();
      expect(tester.getSize(btnFinder), defaultSize);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.getSize(btnFinder), defaultSize);

      // 2. Keyboard focus state must not grow the button by adding a layout border.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(tester.getSize(btnFinder), defaultSize);

      // 3. Disabled state must not shrink when shadow disappears.
      outerSetState(() => enabled = false);
      await tester.pumpAndSettle();
      expect(tester.getSize(btnFinder), defaultSize);
    });

    testWidgets(
        'Game Night category chips never reflow or twitch when pressing or focusing the first three categories',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const categories = [
        'Mixed Chaos',
        'Gaming & Esports',
        'Malaysia & Sea',
        'Movies & Anime',
        'Pop Culture & Music',
        'Science & Weird Facts',
        'Tech & Internet',
      ];

      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          authRepositoryProvider.overrideWithValue(LocalAuthRepository()),
          partyPackCategoriesProvider.overrideWith((ref) async => categories),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PixelTheme.light(),
            home: const GameNightHubView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Map<String, Rect> snapshotRects() => {
            for (final cat in categories)
              cat: tester.getRect(
                find.ancestor(of: find.text(cat), matching: find.byType(PixelButton)),
              ),
          };

      final baseline = snapshotRects();

      for (final target in const ['Mixed Chaos', 'Gaming & Esports', 'Malaysia & Sea']) {
        final targetFinder = find.ancestor(
          of: find.text(target),
          matching: find.byType(PixelButton),
        );

        // Hold pointer down (pressed state) -> zero layout shift.
        final gesture = await tester.startGesture(tester.getCenter(targetFinder));
        await tester.pump();
        expect(snapshotRects(), baseline, reason: 'Layout shifted while pressing $target');

        // Release -> selection changes, zero layout shift.
        await gesture.up();
        await tester.pumpAndSettle();
        expect(snapshotRects(), baseline, reason: 'Layout shifted after selecting $target');
      }

      // Focus chips via keyboard Tab -> zero layout shift.
      for (var i = 0; i < 8; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(snapshotRects(), baseline, reason: 'Layout shifted on keyboard Tab #$i');
      }
    });
  });
}
