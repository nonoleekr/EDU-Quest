import 'package:eduquest/app/eduquest_app.dart';
import 'package:eduquest/data/repositories/auth_repository.dart';
import 'package:eduquest/data/repositories/quiz_repository.dart';
import 'package:eduquest/models/question.dart';
import 'package:eduquest/providers/preferences_provider.dart';
import 'package:eduquest/providers/repository_providers.dart';
import 'package:eduquest/theme/pixel_theme.dart';
import 'package:eduquest/widgets/pixel/pixel_atmosphere.dart';
import 'package:eduquest/widgets/pixel/pixel_sprites.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_repositories.dart';

List<Question> _bank() => [
      for (var i = 0; i < 6; i++)
        Question(
          id: 'atm-$i',
          category: 'Science',
          text: 'Atmosphere Q $i?',
          options: const ['A', 'B', 'C', 'D'],
          correctIndex: 0,
          explanation: 'A',
        ),
    ];

void main() {
  group('PixelAtmosphere (Dungeon & Village pass)', () {
    testWidgets('PixelRankCrestCard progresses across all 5 gamer rank tiers', (tester) async {
      const cases = [
        (xp: 0, tier: 1, label: 'Bronze'),
        (xp: 100, tier: 2, label: 'Silver'),
        (xp: 200, tier: 3, label: 'Gold'),
        (xp: 300, tier: 4, label: 'Diamond'),
        (xp: 450, tier: 5, label: 'Challenger'),
      ];

      for (final c in cases) {
        await tester.pumpWidget(
          MaterialApp(
            theme: PixelTheme.light(),
            home: Scaffold(
              body: Center(child: PixelRankCrestCard(xp: c.xp)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('pixel_rank_crest_card')), findsOneWidget);
        expect(find.text('RANK'), findsOneWidget);
        expect(find.text(c.label), findsOneWidget);
        expect(find.text('Tier ${c.tier}/5'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('New character, head icon, weapon and prop sprites render cleanly in light & dark',
        (tester) async {
      const sprites = [
        PixelSprite.studentAvatar,
        PixelSprite.studentAvatarHead,
        PixelSprite.teacherAvatar,
        PixelSprite.teacherAvatarHead,
        PixelSprite.pencilSword,
        PixelSprite.eraserShield,
        PixelSprite.torch,
        PixelSprite.chest,
        PixelSprite.crystal,
      ];

      for (final theme in [PixelTheme.light(), PixelTheme.dark()]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in sprites) PixelSpriteIcon(s, size: 32),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(PixelSpriteIcon), findsNWidgets(sprites.length));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('PixelSceneBanner switches between Village (light) and Dungeon (dark)',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: PixelTheme.light(),
          home: const Scaffold(body: PixelSceneBanner()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Academy Meadow'), findsOneWidget);
      expect(find.byKey(const Key('pixel_scene_banner_village')), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        MaterialApp(
          theme: PixelTheme.dark(),
          home: const Scaffold(body: PixelSceneBanner()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Dungeon Hall'), findsOneWidget);
      expect(find.byKey(const Key('pixel_scene_banner_dungeon')), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(tester.takeException(), isNull);
    });

    for (final viewport in const [Size(1280, 800), Size(360, 800)]) {
      for (final themeMode in const [ThemeMode.light, ThemeMode.dark]) {
        testWidgets(
            'Student dashboard renders banner and rank crest cleanly at ${viewport.width.toInt()}x${viewport.height.toInt()} (${themeMode.name})',
            (tester) async {
          tester.view.physicalSize = viewport;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final authRepo = LocalAuthRepository();
          final quizRepo = LocalQuizRepository(authRepository: authRepo);
          final container = ProviderContainer(
            overrides: [
              isSupabaseConfiguredProvider.overrideWithValue(false),
              questionRepositoryProvider.overrideWithValue(
                FakeQuestionRepository()..seedWith(_bank()),
              ),
              attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
              profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
              authRepositoryProvider.overrideWithValue(authRepo),
              quizRepositoryProvider.overrideWithValue(quizRepo),
            ],
          );
          addTearDown(container.dispose);
          container.read(themeModeProvider.notifier).state = themeMode;

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: const EduQuestApp(),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Demo Student'));
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('pixel_scene_banner')), findsOneWidget);
          expect(find.byKey(const Key('pixel_rank_crest_card')), findsOneWidget);
          expect(find.text('Start Quiz'), findsOneWidget);
          expect(find.text('Join'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
