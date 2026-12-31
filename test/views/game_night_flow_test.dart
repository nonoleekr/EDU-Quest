import 'dart:math';

import 'package:eduquest/app/eduquest_app.dart';
import 'package:eduquest/data/repositories/auth_repository.dart';
import 'package:eduquest/data/repositories/live_room_repository.dart';
import 'package:eduquest/data/repositories/party_pack_repository.dart';
import 'package:eduquest/data/repositories/quiz_repository.dart';
import 'package:eduquest/models/question.dart';
import 'package:eduquest/providers/ai_providers.dart';
import 'package:eduquest/providers/live_room_providers.dart';
import 'package:eduquest/providers/preferences_provider.dart';
import 'package:eduquest/providers/repository_providers.dart';
import 'package:eduquest/services/ai/ai_provider_adapter.dart';
import 'package:eduquest/theme/pixel_theme.dart';
import 'package:eduquest/views/game_night/game_night_hub_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_ai_provider_adapter.dart';
import '../fakes/fake_repositories.dart';

List<Question> _miniPartyPack() => [
      Question(
        id: 'mp-1',
        category: 'Gaming & Esports',
        text: 'Which studio created Elden Ring?',
        options: const ['FromSoftware', 'Capcom', 'Valve', 'EA'],
        correctIndex: 0,
        explanation: 'FromSoftware created Elden Ring.',
      ),
      Question(
        id: 'mp-2',
        category: 'Malaysia & SEA',
        text: 'What is Malaysia\'s famous pulled milk tea?',
        options: const ['Kopi O', 'Teh Tarik', 'Matcha', 'Thai Tea'],
        correctIndex: 1,
        explanation: 'Teh Tarik is poured between mugs.',
      ),
    ];

void main() {
  testWidgets(
      'Guest opens Game Night from AuthView, hosts Party Pack room with a Pixel Bot, plays through Boss 2x to Podium, and rematches',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final packRepo = PartyPackRepository()..seedForTest(_miniPartyPack());
    final liveRepo = LocalLiveRoomRepository(random: Random(7));
    final authRepo = LocalAuthRepository();
    final quizRepo = LocalQuizRepository(authRepository: authRepo);

    final container = ProviderContainer(
      overrides: [
        isSupabaseConfiguredProvider.overrideWithValue(false),
        questionRepositoryProvider.overrideWithValue(FakeQuestionRepository()),
        attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
        profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
        authRepositoryProvider.overrideWithValue(authRepo),
        quizRepositoryProvider.overrideWithValue(quizRepo),
        partyPackRepositoryProvider.overrideWithValue(packRepo),
        liveRoomRepositoryProvider.overrideWithValue(liveRepo),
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

    // Zero-signup Game Night entry from AuthView.
    await tester.tap(find.byKey(const Key('auth_game_night_button')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('gn_nickname_field')), 'Ronald');
    await tester.ensureVisible(find.byKey(const Key('gn_create_room_button')));
    await tester.tap(find.byKey(const Key('gn_create_room_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('live_room_pin')), findsOneWidget);
    expect(find.text('Ronald'), findsOneWidget);

    // Add a Pixel Bot friend and start Game Night!
    await tester.tap(find.byKey(const Key('live_add_bot_button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('(Bot)'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('live_start_button')));
    await tester.tap(find.byKey(const Key('live_start_button')));
    await tester.pumpAndSettle();

    // Round 1 -> Answer -> Reveal -> Standings (find option by text since options are shuffled)
    final round1Answer = find.text('FromSoftware').evaluate().isNotEmpty
        ? find.text('FromSoftware')
        : find.text('Teh Tarik');
    await tester.ensureVisible(round1Answer);
    await tester.tap(round1Answer);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('live_reveal_button')));
    await tester.tap(find.byKey(const Key('live_reveal_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('live_leaderboard_button')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('live_leaderboard_button')));
    await tester.tap(find.byKey(const Key('live_leaderboard_button')));
    await tester.pumpAndSettle();

    // Advance to Round 2 (Final Boss 2x)
    await tester.ensureVisible(find.byKey(const Key('live_next_question_button')));
    await tester.tap(find.byKey(const Key('live_next_question_button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('FINAL BOSS · 2X PTS'), findsOneWidget);

    final round2Answer = find.text('Teh Tarik').evaluate().isNotEmpty
        ? find.text('Teh Tarik')
        : find.text('FromSoftware');
    await tester.ensureVisible(round2Answer);
    await tester.tap(round2Answer);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('live_reveal_button')));
    await tester.tap(find.byKey(const Key('live_reveal_button')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('live_leaderboard_button')));
    await tester.tap(find.byKey(const Key('live_leaderboard_button')));
    await tester.pumpAndSettle();

    // Show Final Podium & Superlatives, then Rematch back to Lobby!
    await tester.ensureVisible(find.byKey(const Key('live_next_question_button')));
    await tester.tap(find.byKey(const Key('live_next_question_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('live_podium_panel')), findsOneWidget);
    expect(find.text('Party Awards'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('live_rematch_button')));
    await tester.tap(find.byKey(const Key('live_rematch_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('live_start_button')), findsOneWidget);
  });

  testWidgets('Host creates an AI Topic Party Deck room using GenerationMode.partyDeck',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fakeAdapter = FakeAiProviderAdapter();
    final liveRepo = LocalLiveRoomRepository(random: Random(9));
    final packRepo = PartyPackRepository()..seedForTest(_miniPartyPack());
    final authRepo = LocalAuthRepository();
    final container = ProviderContainer(
      overrides: [
        isSupabaseConfiguredProvider.overrideWithValue(false),
        authRepositoryProvider.overrideWithValue(authRepo),
        partyPackRepositoryProvider.overrideWithValue(packRepo),
        liveRoomRepositoryProvider.overrideWithValue(liveRepo),
        aiStudyServiceProvider.overrideWithValue(
          AiStudyService(
            mode: AiMode.freePlan,
            adapter: fakeAdapter,
            isCloudMode: true,
          ),
        ),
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

    await tester.tap(find.byKey(const Key('gn_source_ai_button')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('gn_ai_topic_field')), '90s Anime Classics');
    await tester.ensureVisible(find.byKey(const Key('gn_create_room_button')));
    await tester.tap(find.byKey(const Key('gn_create_room_button')));
    await tester.pumpAndSettle();

    expect(fakeAdapter.recordedRequests, hasLength(1));
    expect(fakeAdapter.recordedRequests.first.mode, GenerationMode.partyDeck);
    expect(fakeAdapter.recordedRequests.first.sourceText, '90s Anime Classics');
    expect(find.byKey(const Key('live_room_pin')), findsOneWidget);
  });

  for (final viewport in const [Size(1280, 800), Size(390, 844)]) {
    for (final themeMode in const [ThemeMode.light, ThemeMode.dark]) {
      testWidgets(
          'GameNightHubView renders cleanly at ${viewport.width.toInt()}x${viewport.height.toInt()} (${themeMode.name})',
          (tester) async {
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final packRepo = PartyPackRepository()..seedForTest(_miniPartyPack());
        final container = ProviderContainer(
          overrides: [
            isSupabaseConfiguredProvider.overrideWithValue(false),
            partyPackRepositoryProvider.overrideWithValue(packRepo),
            liveRoomRepositoryProvider.overrideWithValue(LocalLiveRoomRepository()),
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
              home: const GameNightHubView(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('gn_create_room_button')), findsOneWidget);
        expect(find.byKey(const Key('gn_join_button')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
