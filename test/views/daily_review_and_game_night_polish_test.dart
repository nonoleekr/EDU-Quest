import 'dart:math';

import 'package:eduquest/data/local/demo_store.dart';
import 'package:eduquest/data/repositories/auth_repository.dart';
import 'package:eduquest/data/repositories/daily_quest_repository.dart';
import 'package:eduquest/data/repositories/live_room_repository.dart';
import 'package:eduquest/models/daily_quest.dart';
import 'package:eduquest/models/live_room.dart';
import 'package:eduquest/models/question.dart';
import 'package:eduquest/models/quiz.dart';
import 'package:eduquest/providers/daily_quest_providers.dart';
import 'package:eduquest/providers/live_room_providers.dart';
import 'package:eduquest/providers/repository_providers.dart';
import 'package:eduquest/theme/pixel_theme.dart';
import 'package:eduquest/views/daily/daily_quest_view.dart';
import 'package:eduquest/views/game_night/live_room_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_repositories.dart';

List<Question> _sampleQuestions() => [
      for (var i = 0; i < 6; i++)
        Question(
          id: 'rev-q-$i',
          category: 'Computing Basics',
          text: 'Review Question $i?',
          options: [
            'RightAnswer$i',
            'WrongOne$i',
            'WrongTwo$i',
            'WrongThree$i',
          ],
          correctIndex: 0,
          explanation: 'Explanation for question $i.',
        ),
    ];

class _SimulatedCloudDailyQuestRepository extends DailyQuestRepository {
  _SimulatedCloudDailyQuestRepository({
    required super.questionRepository,
    super.store,
  });

  final List<Question> _cloudSource = _sampleQuestions().take(5).toList();

  @override
  Future<({DailyQuest quest, DailyQuestResult? existingResult, DailyQuestProgress? inProgress})>
      loadQuest({
    DateTime? now,
    String scopeId = 'guest',
    String? signedInUserId,
  }) async {
    const dateYmd = '2027-01-02';
    final quest = DailyQuest(
      questDate: dateYmd,
      questNumber: 1,
      title: 'Cloud Quest #1',
      isCloud: true,
      questions: [
        for (var i = 0; i < _cloudSource.length; i++)
          DailyQuestQuestion(
            question: Question(
              id: _cloudSource[i].id,
              category: _cloudSource[i].category,
              text: _cloudSource[i].text,
              options: _cloudSource[i].options,
              correctIndex: -1, // Stripped server-side until submit
              explanation: '',
            ),
            stage: DailyStage.forIndex(i),
            timeLimitSec: DailyStage.forIndex(i).timeLimitSec,
            multiplier: DailyStage.forIndex(i).multiplier,
          ),
      ],
    );
    final existing = getSavedResult(dateYmd, scopeId: scopeId);
    return (
      quest: quest,
      existingResult: existing,
      inProgress: existing != null ? null : getInProgress(dateYmd, scopeId: scopeId),
    );
  }

  @override
  Future<DailyQuestResult> submitAttempt({
    required DailyQuest quest,
    required List<int?> selectedIndexes,
    required List<int> perQuestionMs,
    String scopeId = 'guest',
    String? signedInUserId,
    String? startedByUserId,
  }) async {
    final reviews = [
      for (final q in _cloudSource)
        QuestionReview(
          questionId: q.id,
          correctIndex: q.correctIndex,
          explanation: q.explanation,
        ),
    ];
    final tiles = <DailyTile>[];
    var correct = 0;
    for (var i = 0; i < _cloudSource.length; i++) {
      final sel = selectedIndexes[i];
      if (sel == null) {
        tiles.add(DailyTile.skipped);
      } else if (sel == _cloudSource[i].correctIndex) {
        tiles.add(DailyTile.fastCorrect);
        correct++;
      } else {
        tiles.add(DailyTile.wrong);
      }
    }
    final result = DailyQuestResult(
      questDate: quest.questDate,
      questNumber: quest.questNumber,
      title: quest.title,
      tiles: tiles,
      correct: correct,
      total: _cloudSource.length,
      score: correct * 1200,
      elapsedMs: perQuestionMs.fold(0, (a, b) => a + b),
      streakAfter: 1,
      reviews: reviews,
      selectedAnswers: List<int?>.from(selectedIndexes),
      completedAt: DateTime.utc(2027, 1, 2, 1, 30),
    );
    // Persist directly through store by delegating to local save via JSON round-trip.
    await store?.writeJson('daily_quest_v1::$scopeId', {
      'results': {quest.questDate: result.toJson()},
      'stats': const DailyQuestStats(
        currentStreak: 1,
        bestStreak: 1,
        lastCompletedDate: '2027-01-02',
        totalCompleted: 1,
      ).toJson(),
    });
    return result;
  }
}

void main() {
  group('Daily Quest Answer Review', () {
    testWidgets(
      'Offline Daily Quest shows Answer Review with correct answers, selections, and explanations, and persists on reopen',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final now = DateTime.utc(2027, 1, 2, 2, 0);
        final qRepo = FakeQuestionRepository()..seedWith(_sampleQuestions());
        final store = FakeDemoStore();

        final container = ProviderContainer(
          overrides: [
            isSupabaseConfiguredProvider.overrideWithValue(false),
            questionRepositoryProvider.overrideWithValue(qRepo),
            authRepositoryProvider.overrideWithValue(LocalAuthRepository()),
            dailyQuestStoreProvider.overrideWithValue(store),
            dailyQuestNowProvider.overrideWithValue(() => now),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PixelTheme.light(),
              home: DailyQuestView(key: UniqueKey()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('daily_start_button')));
        await tester.pump();

        // Answer all 5 stages: pick WrongOne on stage 0, RightAnswer on stages 1..4.
        for (var stage = 0; stage < 5; stage++) {
          final targetFinder = stage == 0
              ? find.textContaining('WrongOne')
              : find.textContaining('RightAnswer');
          await tester.ensureVisible(targetFinder.first);
          await tester.tap(targetFinder.first);
          await tester.pump();

          await tester.ensureVisible(find.byKey(const Key('daily_submit_button')));
          await tester.tap(find.byKey(const Key('daily_submit_button')));
          await tester.pump();

          await tester.ensureVisible(find.byKey(const Key('daily_next_button')));
          await tester.tap(find.byKey(const Key('daily_next_button')));
          await tester.pumpAndSettle();
        }

        expect(find.byKey(const Key('daily_result_panel')), findsOneWidget);
        expect(find.byKey(const Key('daily_answer_review_section')), findsOneWidget);
        for (var i = 0; i < 5; i++) {
          expect(find.byKey(Key('daily_review_card_$i')), findsOneWidget);
        }
        // Stage 0 was answered wrong -> both "Your answer:" and "Correct answer:" appear.
        expect(find.textContaining('Correct answer: RightAnswer'), findsOneWidget);
        expect(find.textContaining('Explanation for question'), findsNWidgets(5));

        // Reopen DailyQuestView with a fresh repository reading from the same store.
        final reopenedContainer = ProviderContainer(
          overrides: [
            isSupabaseConfiguredProvider.overrideWithValue(false),
            questionRepositoryProvider.overrideWithValue(qRepo),
            authRepositoryProvider.overrideWithValue(LocalAuthRepository()),
            dailyQuestStoreProvider.overrideWithValue(store),
            dailyQuestNowProvider.overrideWithValue(() => now),
          ],
        );
        addTearDown(reopenedContainer.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: reopenedContainer,
            child: MaterialApp(
              theme: PixelTheme.dark(),
              home: DailyQuestView(key: UniqueKey()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('daily_result_panel')), findsOneWidget);
        expect(find.byKey(const Key('daily_answer_review_section')), findsOneWidget);
        expect(find.textContaining('Correct answer: RightAnswer'), findsOneWidget);
        expect(find.textContaining('Explanation for question'), findsNWidgets(5));
      },
    );

    testWidgets(
      'Online Daily Quest shows server-returned Answer Review after completion',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final now = DateTime.utc(2027, 1, 2, 2, 0);
        final qRepo = FakeQuestionRepository()..seedWith(_sampleQuestions());
        final store = FakeDemoStore();
        final cloudRepo = _SimulatedCloudDailyQuestRepository(
          questionRepository: qRepo,
          store: store,
        );

        final container = ProviderContainer(
          overrides: [
            isSupabaseConfiguredProvider.overrideWithValue(false),
            questionRepositoryProvider.overrideWithValue(qRepo),
            authRepositoryProvider.overrideWithValue(LocalAuthRepository()),
            dailyQuestRepositoryProvider.overrideWithValue(cloudRepo),
            dailyQuestNowProvider.overrideWithValue(() => now),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PixelTheme.light(),
              home: DailyQuestView(key: UniqueKey()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('daily_start_button')));
        await tester.pump();

        // In cloud mode, Submit advances automatically until stage 5 finishes.
        for (var stage = 0; stage < 5; stage++) {
          final targetFinder = stage == 0
              ? find.textContaining('WrongOne')
              : find.textContaining('RightAnswer');
          await tester.ensureVisible(targetFinder.first);
          await tester.tap(targetFinder.first);
          await tester.pump();

          await tester.ensureVisible(find.byKey(const Key('daily_submit_button')));
          await tester.tap(find.byKey(const Key('daily_submit_button')));
          await tester.pumpAndSettle();
        }

        expect(find.byKey(const Key('daily_result_panel')), findsOneWidget);
        expect(find.byKey(const Key('daily_answer_review_section')), findsOneWidget);
        expect(find.textContaining('Correct answer: RightAnswer0'), findsOneWidget);
        expect(find.textContaining('Explanation for question 0.'), findsOneWidget);
      },
    );
  });

  group('Game Night Polish & Security', () {
    Future<({LocalLiveRoomRepository repo, LiveRoomState room})> createTwoPlayerRoom() async {
      final repo = LocalLiveRoomRepository(random: Random(42));
      final created = await repo.createRoom(
        hostUserId: 'host-1',
        hostDisplayName: 'HostRonald',
        hostAvatarId: 'studentAvatar',
        title: 'Game Night · Test',
        sourceType: LiveSourceType.pack,
        questions: _sampleQuestions().take(2).toList(),
      );
      await repo.joinRoomByPin(
        userId: 'guest-2',
        pin: created.pin,
        displayName: 'GuestAlex',
        avatarId: 'crown',
      );
      final hostSnapshot = await repo.fetchRoomState(roomId: created.id, userId: 'host-1');
      return (repo: repo, room: hostSnapshot);
    }

    testWidgets('Joiner cannot claim host; only current host can transfer host with confirmation',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final setup = await createTwoPlayerRoom();
      final guestState = await setup.repo.fetchRoomState(
        roomId: setup.room.id,
        userId: 'guest-2',
      );

      // 1. Mount as Guest: no Claim Host button and no Make Host button.
      final guestContainer = ProviderContainer(
        overrides: [liveRoomRepositoryProvider.overrideWithValue(setup.repo)],
      );
      addTearDown(guestContainer.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: guestContainer,
          child: MaterialApp(
            theme: PixelTheme.light(),
            home: LiveRoomView(
              key: UniqueKey(),
              initialRoom: guestState,
              currentUserId: 'guest-2',
              currentDisplayName: 'GuestAlex',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('live_claim_host_button')), findsNothing);
      expect(find.text('Claim Host'), findsNothing);
      expect(find.byKey(const Key('live_make_host_host-1')), findsNothing);
      expect(find.text('Waiting for host to start the match...'), findsOneWidget);

      // 2. Mount as Host: Make Host button appears for GuestAlex, transfers after confirmation.
      final hostContainer = ProviderContainer(
        overrides: [liveRoomRepositoryProvider.overrideWithValue(setup.repo)],
      );
      addTearDown(hostContainer.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: hostContainer,
          child: MaterialApp(
            theme: PixelTheme.light(),
            home: LiveRoomView(
              key: UniqueKey(),
              initialRoom: setup.room,
              currentUserId: 'host-1',
              currentDisplayName: 'HostRonald',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('live_make_host_guest-2')), findsOneWidget);
      await tester.tap(find.byKey(const Key('live_make_host_guest-2')));
      await tester.pumpAndSettle();

      expect(find.text('Transfer Host?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('live_confirm_transfer_host_button')));
      await tester.pumpAndSettle();

      // Former host now waits for the new host and has no Start button.
      expect(find.byKey(const Key('live_start_button')), findsNothing);
      expect(find.text('Waiting for host to start the match...'), findsOneWidget);
      final latest = await setup.repo.fetchRoomState(roomId: setup.room.id, userId: 'guest-2');
      expect(latest.hostId, 'guest-2');
    });

    testWidgets('Reaction buttons pop floating emoji bursts for clicker and peers',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final setup = await createTwoPlayerRoom();
      final container = ProviderContainer(
        overrides: [liveRoomRepositoryProvider.overrideWithValue(setup.repo)],
      );
      addTearDown(container.dispose);

      final peerEvents = <LiveEmoteEvent>[];
      final peerSub = setup.repo.watchEmotes(setup.room.id).listen(peerEvents.add);
      addTearDown(peerSub.cancel);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PixelTheme.light(),
            home: LiveRoomView(
              initialRoom: setup.room,
              currentUserId: 'host-1',
              currentDisplayName: 'HostRonald',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('live_emote_gg')));
      await tester.pump(const Duration(milliseconds: 250));

      // Floating labeled banner + emojis appear on screen for clicker and stream to peers.
      expect(find.text('HostRonald: GG!'), findsOneWidget);
      expect(find.text('🎉'), findsWidgets);
      expect(peerEvents, hasLength(1));
      expect(peerEvents.first.label, 'GG!');

      // Incoming peer reaction also pops on screen.
      await setup.repo.sendEmote(
        roomId: setup.room.id,
        senderName: 'GuestAlex',
        label: 'HYPE!',
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('GuestAlex: HYPE!'), findsOneWidget);
      expect(find.text('🔥'), findsWidgets);

      // Let animations finish and clean up cleanly.
      await tester.pumpAndSettle();
      expect(find.text('HostRonald: GG!'), findsNothing);
      expect(find.text('GuestAlex: HYPE!'), findsNothing);
    });

    testWidgets(
      'Host cannot reveal early while players have not locked in; auto-advances to Reveal once all players answer',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final setup = await createTwoPlayerRoom();
        final container = ProviderContainer(
          overrides: [liveRoomRepositoryProvider.overrideWithValue(setup.repo)],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PixelTheme.light(),
              home: LiveRoomView(
                initialRoom: setup.room,
                currentUserId: 'host-1',
                currentDisplayName: 'HostRonald',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('live_start_button')));
        await tester.pumpAndSettle();

        // No manual Reveal Answer button exists.
        expect(find.byKey(const Key('live_reveal_button')), findsNothing);
        expect(find.byKey(const Key('live_waiting_status')), findsOneWidget);

        // Host answers first (1/2 locked in) -> stays on Question waiting for GuestAlex!
        await tester.tap(find.byKey(const Key('live_option_0')));
        await tester.pump(const Duration(milliseconds: 1000));

        expect(find.byKey(const Key('live_leaderboard_button')), findsNothing);
        expect(find.textContaining('1/2'), findsWidgets);

        // GuestAlex locks in (2/2) -> automatically jumps to Round Reveal!
        await setup.repo.submitAnswer(
          roomId: setup.room.id,
          userId: 'guest-2',
          questionIndex: 0,
          selectedIndex: 0,
        );
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('live_leaderboard_button')), findsOneWidget);
        expect(find.textContaining('Show Standings'), findsOneWidget);
      },
    );
  });
}
