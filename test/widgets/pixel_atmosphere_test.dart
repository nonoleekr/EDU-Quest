import 'package:eduquest/app/eduquest_app.dart';
import 'package:eduquest/data/repositories/auth_repository.dart';
import 'package:eduquest/data/repositories/quiz_repository.dart';
import 'package:eduquest/models/question.dart';
import 'package:eduquest/providers/preferences_provider.dart';
import 'package:eduquest/providers/repository_providers.dart';
import 'package:eduquest/theme/pixel_theme.dart';
import 'package:eduquest/widgets/pixel/pixel_atmosphere.dart';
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
    testWidgets('PixelXpTreeCard progresses across all 5 growth stages', (tester) async {
      const cases = [
        (xp: 0, stage: 1, label: 'Sprout'),
        (xp: 100, stage: 2, label: 'Sapling'),
        (xp: 250, stage: 3, label: 'Young Oak'),
        (xp: 350, stage: 4, label: 'Great Oak'),
        (xp: 900, stage: 5, label: 'Golden Oak'),
      ];

      for (final c in cases) {
        await tester.pumpWidget(
          MaterialApp(
            theme: PixelTheme.light(),
            home: Scaffold(
              body: Center(child: PixelXpTreeCard(xp: c.xp)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(c.label), findsOneWidget);
        expect(find.text('Stage ${c.stage}/5'), findsOneWidget);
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
      final lightImg = tester.widget<Image>(find.byType(Image));
      expect((lightImg.image as AssetImage).assetName, PixelSceneBanner.villageAsset);

      await tester.pumpWidget(
        MaterialApp(
          theme: PixelTheme.dark(),
          home: const Scaffold(body: PixelSceneBanner()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Dungeon Hall'), findsOneWidget);
      final darkImg = tester.widget<Image>(find.byType(Image));
      expect((darkImg.image as AssetImage).assetName, PixelSceneBanner.dungeonAsset);
    });

    for (final viewport in const [Size(1280, 800), Size(360, 800)]) {
      for (final themeMode in const [ThemeMode.light, ThemeMode.dark]) {
        testWidgets(
            'Student dashboard renders banner and XP tree cleanly at ${viewport.width.toInt()}x${viewport.height.toInt()} (${themeMode.name})',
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
          expect(find.byKey(const Key('pixel_xp_tree_card')), findsOneWidget);
          expect(find.text('Start Quiz'), findsOneWidget);
          expect(find.text('Join'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
