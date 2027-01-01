import 'package:eduquest/app/eduquest_app.dart';
import 'package:eduquest/data/local/demo_store.dart';
import 'package:eduquest/data/repositories/auth_repository.dart';
import 'package:eduquest/data/repositories/quiz_repository.dart';
import 'package:eduquest/models/question.dart';
import 'package:eduquest/providers/daily_quest_providers.dart';
import 'package:eduquest/providers/preferences_provider.dart';
import 'package:eduquest/providers/repository_providers.dart';
import 'package:eduquest/services/discord/discord_activity_bridge.dart';
import 'package:eduquest/theme/pixel_theme.dart';
import 'package:eduquest/views/daily/daily_quest_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_repositories.dart';

class _MemoryDemoStore implements DemoStore {
  final Map<String, String> _data = {};
  @override
  String? read(String key) => _data[key];
  @override
  Future<void> write(String key, String value) async => _data[key] = value;
  @override
  Future<void> clear() async => _data.clear();
}

List<Question> _dailyTestBank() => [
      for (var i = 0; i < 8; i++)
        Question(
          id: 'dq-bank-$i',
          category: 'Computing Basics',
          text: 'Daily challenge question $i?',
          options: const ['Right Answer', 'Option B', 'Option C', 'Option D'],
          correctIndex: 0,
          explanation: 'Option A is correct for question $i.',
        ),
    ];

void main() {
  testWidgets('Guest launches Daily Quest from AuthView without signup, finishes 5 stages, copies share grid, and locks for the day',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    String? copiedText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        copiedText = args['text'] as String?;
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    final dailyStore = _MemoryDemoStore();
    final questionRepo = FakeQuestionRepository()..seedWith(_dailyTestBank());
    final authRepo = LocalAuthRepository();
    final quizRepo = LocalQuizRepository(authRepository: authRepo);

    final container = ProviderContainer(
      overrides: [
        isSupabaseConfiguredProvider.overrideWithValue(false),
        questionRepositoryProvider.overrideWithValue(questionRepo),
        attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
        profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
        authRepositoryProvider.overrideWithValue(authRepo),
        quizRepositoryProvider.overrideWithValue(quizRepo),
        dailyQuestStoreProvider.overrideWithValue(dailyStore),
        dailyQuestNowProvider.overrideWithValue(() => DateTime.utc(2026, 12, 31, 6, 0)),
        discordActivityContextProvider.overrideWithValue(DiscordActivityContext.standalone),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const EduQuestApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Zero-signup entry straight from AuthView.
    expect(find.byKey(const Key('auth_play_daily_quest_button')), findsOneWidget);
    await tester.tap(find.byKey(const Key('auth_play_daily_quest_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('daily_quest_title')), findsOneWidget);
    expect(find.text('Daily Quest #31'), findsOneWidget);
    expect(find.byKey(const Key('daily_start_button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('daily_start_button')));
    await tester.pumpAndSettle();

    // Complete all 5 escalating stages (including Boss 2x on stage 5), finding
    // the correct answer by text since options are deterministically shuffled.
    for (var stage = 0; stage < 5; stage++) {
      if (stage == 4) {
        expect(find.textContaining('Boss 2x'), findsOneWidget);
      }
      await tester.ensureVisible(find.text('Right Answer'));
      await tester.tap(find.text('Right Answer'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('daily_submit_button')));
      await tester.tap(find.byKey(const Key('daily_submit_button')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('daily_next_button')));
      await tester.tap(find.byKey(const Key('daily_next_button')));
      await tester.pumpAndSettle();
    }

    expect(find.byKey(const Key('daily_result_panel')), findsOneWidget);
    expect(find.byKey(const Key('daily_countdown_text')), findsOneWidget);
    expect(find.textContaining('5 / 5 correct'), findsOneWidget);
    expect(find.textContaining('Streak: 1 Day'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('daily_copy_share_button')));
    await tester.tap(find.byKey(const Key('daily_copy_share_button')));
    await tester.pumpAndSettle();

    expect(copiedText, isNotNull);
    expect(copiedText, contains('EduQuest Daily #31 — 5/5'));
    expect(copiedText, contains('🟩🟩🟩🟩🟩'));

    // Navigate back and re-open Daily Quest -> locked to today's saved result!
    await tester.tap(find.text('Back to EduQuest'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('auth_play_daily_quest_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('daily_result_panel')), findsOneWidget);
  });

  for (final viewport in const [Size(1280, 800), Size(390, 844)]) {
    for (final themeMode in const [ThemeMode.light, ThemeMode.dark]) {
      testWidgets(
          'DailyQuestView renders cleanly at ${viewport.width.toInt()}x${viewport.height.toInt()} (${themeMode.name})',
          (tester) async {
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final questionRepo = FakeQuestionRepository()..seedWith(_dailyTestBank());
        final container = ProviderContainer(
          overrides: [
            isSupabaseConfiguredProvider.overrideWithValue(false),
            questionRepositoryProvider.overrideWithValue(questionRepo),
            dailyQuestStoreProvider.overrideWithValue(_MemoryDemoStore()),
            dailyQuestNowProvider.overrideWithValue(() => DateTime.utc(2026, 12, 31, 6, 0)),
            discordActivityContextProvider.overrideWithValue(
              const DiscordActivityContext(
                isEmbedded: true,
                instanceId: 'discord-inst-1',
                proxyOrigin: 'https://123.discordsays.com',
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.read(themeModeProvider.notifier).state = themeMode;

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PixelTheme.light(),
              darkTheme: PixelTheme.dark(),
              themeMode: themeMode,
              home: const DailyQuestView(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Daily Quest #31'), findsOneWidget);
        expect(find.text('Discord Activity'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
