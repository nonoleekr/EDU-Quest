import 'package:eduquest/data/local/demo_store.dart';
import 'package:eduquest/data/local/user_scope.dart';
import 'package:eduquest/data/repositories/auth_repository.dart';
import 'package:eduquest/data/repositories/daily_quest_repository.dart';
import 'package:eduquest/models/daily_quest.dart';
import 'package:eduquest/models/question.dart';
import 'package:eduquest/providers/daily_quest_providers.dart';
import 'package:eduquest/providers/repository_providers.dart';
import 'package:eduquest/theme/pixel_theme.dart';
import 'package:eduquest/views/daily/daily_quest_view.dart';
import 'package:eduquest/widgets/pixel/pixel_button.dart';
import 'package:eduquest/widgets/pixel/pixel_option_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_repositories.dart';

List<Question> _offlineBank() => [
      for (var i = 0; i < 8; i++)
        Question(
          id: 'dq-ts-$i',
          category: 'Computing Basics',
          text: 'Offline Q $i?',
          options: const ['Right Choice', 'Wrong One', 'Wrong Two', 'Wrong Three'],
          correctIndex: 0,
          explanation: 'Explanation for offline Q $i.',
        ),
    ];

DailyQuest _cloudQuest() => DailyQuest(
      questDate: '2026-12-31',
      questNumber: 31,
      title: 'Cloud Test Quest',
      isCloud: true,
      questions: [
        for (var i = 0; i < 5; i++)
          DailyQuestQuestion(
            question: Question(
              id: 'cloud-ts-$i',
              category: 'Cloud',
              text: 'Cloud Q $i?',
              options: const ['Alpha', 'Beta', 'Gamma', 'Delta'],
              correctIndex: -1, // Server strips correct_index in cloud quests.
              explanation: '',
            ),
            stage: DailyStage.forIndex(i),
            timeLimitSec: DailyStage.forIndex(i).timeLimitSec,
            multiplier: DailyStage.forIndex(i).multiplier,
          ),
      ],
    );

class _FakeCloudDailyQuestRepository extends DailyQuestRepository {
  _FakeCloudDailyQuestRepository({
    required super.questionRepository,
    required super.store,
    required this.cloudQuest,
    this.failSubmitTimes = 0,
  });

  final DailyQuest cloudQuest;
  int failSubmitTimes;
  int submitCallCount = 0;
  List<int?>? lastSubmittedIndexes;
  List<int>? lastSubmittedMs;

  @override
  Future<({DailyQuest quest, DailyQuestResult? existingResult, DailyQuestProgress? inProgress})>
      loadQuest({
    DateTime? now,
    String scopeId = UserScope.guestScopeId,
    String? signedInUserId,
  }) async {
    final existing = getSavedResult(cloudQuest.questDate, scopeId: scopeId);
    return (
      quest: cloudQuest,
      existingResult: existing,
      inProgress: existing != null ? null : getInProgress(cloudQuest.questDate, scopeId: scopeId),
    );
  }

  @override
  Future<DailyQuestResult> submitAttempt({
    required DailyQuest quest,
    required List<int?> selectedIndexes,
    required List<int> perQuestionMs,
    String scopeId = UserScope.guestScopeId,
    String? signedInUserId,
    String? startedByUserId,
  }) async {
    submitCallCount += 1;
    lastSubmittedIndexes = List<int?>.from(selectedIndexes);
    lastSubmittedMs = List<int>.from(perQuestionMs);
    if (failSubmitTimes > 0) {
      failSubmitTimes -= 1;
      throw Exception('Simulated network outage');
    }
    await clearInProgress(scopeId: scopeId);
    return DailyQuestResult(
      questDate: quest.questDate,
      questNumber: quest.questNumber,
      title: quest.title,
      tiles: const [
        DailyTile.correct,
        DailyTile.correct,
        DailyTile.skipped,
        DailyTile.fastCorrect,
        DailyTile.fastCorrect,
      ],
      correct: 4,
      total: quest.questions.length,
      score: 6500,
      elapsedMs: perQuestionMs.fold<int>(0, (s, ms) => s + ms),
      streakAfter: 1,
      completedAt: DateTime.utc(2026, 12, 31, 6, 5),
    );
  }
}

void main() {
  group('Part 1: Daily Quest select-before-submit timer and online TIME UP', () {
    testWidgets(
        'offline: selecting does not stop timer, last choice is submitted, and time is measured at Submit',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var now = DateTime.utc(2026, 12, 31, 6, 0, 0);
      final store = FakeDemoStore();
      final questionRepo = FakeQuestionRepository()..seedWith(_offlineBank());
      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(questionRepo),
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

      // Start screen mentions changing answer until submit and faster answers earning more points.
      expect(find.textContaining('change your answer until you press Submit'), findsOneWidget);
      expect(find.textContaining('answering faster earns more points'), findsOneWidget);

      await tester.tap(find.byKey(const Key('daily_start_button')));
      await tester.pump();

      // Submit button starts disabled until an option is selected.
      final submitBefore = tester.widget<PixelButton>(find.byKey(const Key('daily_submit_button')));
      expect(submitBefore.label, 'Submit Answer');
      expect(submitBefore.onPressed, isNull);

      // Select a wrong option at t = 2s -> timer keeps running and stage stays unlocked.
      for (var i = 0; i < 8; i++) {
        now = now.add(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));
      }
      await tester.tap(find.text('Wrong One'));
      await tester.pump();
      expect(find.byKey(const Key('daily_next_button')), findsNothing);
      expect(tester.widget<PixelButton>(find.byKey(const Key('daily_submit_button'))).onPressed,
          isNotNull);

      // Timer keeps ticking after selection: advance 4s (to t = 6s -> 14s remaining).
      for (var i = 0; i < 16; i++) {
        now = now.add(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(find.text('14s'), findsOneWidget);

      // Change selection via keyboard shortcut to whichever display tile holds 'Right Choice'.
      final rightDisplayIdx = [
        for (var i = 0; i < 4; i++)
          tester.widget<PixelOptionTile>(find.byKey(Key('daily_option_$i'))).text,
      ].indexOf('Right Choice');
      expect(rightDisplayIdx, isNonNegative);
      final letterKeys = [
        LogicalKeyboardKey.keyA,
        LogicalKeyboardKey.keyB,
        LogicalKeyboardKey.keyC,
        LogicalKeyboardKey.keyD,
      ];
      await tester.sendKeyEvent(letterKeys[rightDisplayIdx]);
      await tester.pump();

      // Wait another 4s so total elapsed at Submit is exactly 10,000 ms (50% of 20s -> 1250 pts).
      for (var i = 0; i < 16; i++) {
        now = now.add(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(find.text('10s'), findsOneWidget);

      await tester.tap(find.byKey(const Key('daily_submit_button')));
      await tester.pump();

      // Last choice ('Right Choice') is graded, and time used is measured at Submit (10,000 ms -> +1250 PTS).
      expect(find.text('+1250 PTS'), findsOneWidget);
      expect(find.textContaining('Explanation for offline Q'), findsOneWidget);
      expect(find.byKey(const Key('daily_next_button')), findsOneWidget);

      final saved = container
          .read(dailyQuestRepositoryProvider)
          .getInProgress('2026-12-31', scopeId: UserScope.guestScopeId);
      expect(saved, isNotNull);
      expect(saved!.perQuestionMs[0], 10000);
      expect(saved.selectedAnswers[0], 0);
    });

    testWidgets(
        'offline: timeout with selected right/wrong/none awards 1000/0/0 (and 2000 on Boss), records full limit, and keeps TIME UP after leaving and returning on last stage',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var now = DateTime.utc(2026, 12, 31, 6, 0, 0);
      final store = FakeDemoStore();
      final questionRepo = FakeQuestionRepository()..seedWith(_offlineBank());
      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(questionRepo),
          authRepositoryProvider.overrideWithValue(LocalAuthRepository()),
          dailyQuestStoreProvider.overrideWithValue(store),
          dailyQuestNowProvider.overrideWithValue(() => now),
        ],
      );
      addTearDown(container.dispose);

      Future<void> pumpDaily() async {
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
      }

      Future<void> letExpire(int seconds) async {
        for (var i = 0; i < seconds * 4 + 4; i++) {
          now = now.add(const Duration(milliseconds: 250));
          await tester.pump(const Duration(milliseconds: 250));
        }
      }

      await pumpDaily();
      await tester.tap(find.byKey(const Key('daily_start_button')));
      await tester.pump();

      // Stage 1 (20s, 1x): select 'Right Choice', let time run out -> 1000 pts, full 20,000 ms, TIME UP + explanation.
      await tester.tap(find.text('Right Choice'));
      await tester.pump();
      await letExpire(20);
      expect(find.text('TIME UP · +1000 PTS'), findsOneWidget);
      expect(find.textContaining('Explanation for offline Q'), findsOneWidget);
      expect(find.byKey(const Key('daily_next_button')), findsOneWidget);
      expect(
        container
            .read(dailyQuestRepositoryProvider)
            .getInProgress('2026-12-31', scopeId: UserScope.guestScopeId)!
            .perQuestionMs[0],
        20000,
      );

      // Stage 2 (20s, 1x): select 'Wrong One', let time run out -> 0 pts, TIME UP + explanation.
      await tester.tap(find.byKey(const Key('daily_next_button')));
      await tester.pump();
      await tester.tap(find.text('Wrong One'));
      await tester.pump();
      await letExpire(20);
      expect(find.text('TIME UP · 0 PTS'), findsOneWidget);
      expect(find.textContaining('Explanation for offline Q'), findsOneWidget);

      // Stage 3 (20s, 1x): select nothing, let time run out -> skipped, 0 pts, TIME UP.
      await tester.tap(find.byKey(const Key('daily_next_button')));
      await tester.pump();
      await letExpire(20);
      expect(find.text('TIME UP · 0 PTS'), findsOneWidget);
      expect(
        container
            .read(dailyQuestRepositoryProvider)
            .getInProgress('2026-12-31', scopeId: UserScope.guestScopeId)!
            .selectedAnswers[2],
        isNull,
      );

      // Stage 4 (Speed, 12s): submit quickly.
      await tester.tap(find.byKey(const Key('daily_next_button')));
      await tester.pump();
      await tester.tap(find.text('Right Choice'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('daily_submit_button')));
      await tester.pump();

      // Stage 5 (Boss 2x, 20s): select 'Right Choice', let time run out -> 2000 pts, TIME UP.
      await tester.tap(find.byKey(const Key('daily_next_button')));
      await tester.pump();
      await tester.tap(find.text('Right Choice'));
      await tester.pump();
      await letExpire(20);
      expect(find.text('TIME UP · BOSS 2X! +2000 PTS'), findsOneWidget);
      expect(find.textContaining('Explanation for offline Q'), findsOneWidget);

      // Leave and return on locked final stage -> TIME UP still shows even though an answer was selected!
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pump();
      await pumpDaily();
      expect(find.text('TIME UP · BOSS 2X! +2000 PTS'), findsOneWidget);
      expect(find.byKey(const Key('daily_next_button')), findsOneWidget);
    });

    testWidgets(
        'online: Submit advances straight to next stage, last stage says Finish Daily Quest, TIME UP never hints correctness, and failed submit can be retried',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var now = DateTime.utc(2026, 12, 31, 6, 0, 0);
      final store = FakeDemoStore();
      final questionRepo = FakeQuestionRepository()..seedWith(_offlineBank());
      final cloudRepo = _FakeCloudDailyQuestRepository(
        questionRepository: questionRepo,
        store: store,
        cloudQuest: _cloudQuest(),
        failSubmitTimes: 1,
      );

      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(questionRepo),
          authRepositoryProvider.overrideWithValue(LocalAuthRepository()),
          dailyQuestStoreProvider.overrideWithValue(store),
          dailyQuestRepositoryProvider.overrideWithValue(cloudRepo),
          dailyQuestNowProvider.overrideWithValue(() => now),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PixelTheme.dark(),
            home: DailyQuestView(key: UniqueKey()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('daily_start_button')));
      await tester.pump();

      // Stage 1: select Alpha, switch to Gamma at 4s, submit at 7s -> straight to Stage 2/5 (no result panel).
      await tester.tap(find.text('Alpha'));
      await tester.pump();
      for (var i = 0; i < 16; i++) {
        now = now.add(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));
      }
      await tester.tap(find.text('Gamma'));
      await tester.pump();
      for (var i = 0; i < 12; i++) {
        now = now.add(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));
      }
      await tester.tap(find.byKey(const Key('daily_submit_button')));
      await tester.pump();
      expect(find.textContaining('Stage 2/5'), findsOneWidget);
      expect(find.textContaining('PTS'), findsNothing);

      // Stage 2: select Beta, let time run out -> 'TIME UP · ANSWER SAVED', no right/wrong hint.
      await tester.tap(find.text('Beta'));
      await tester.pump();
      for (var i = 0; i < 84; i++) {
        now = now.add(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(find.text('TIME UP · ANSWER SAVED'), findsOneWidget);
      expect(find.textContaining('PTS'), findsNothing);
      expect(find.textContaining('NOT QUITE'), findsNothing);
      expect(find.byKey(const Key('daily_next_button')), findsOneWidget);
      await tester.tap(find.byKey(const Key('daily_next_button')));
      await tester.pump();

      // Stage 3: select nothing, let time run out -> 'TIME UP · NO ANSWER'.
      for (var i = 0; i < 84; i++) {
        now = now.add(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(find.text('TIME UP · NO ANSWER'), findsOneWidget);
      expect(find.byKey(const Key('daily_next_button')), findsOneWidget);
      await tester.tap(find.byKey(const Key('daily_next_button')));
      await tester.pump();

      // Stage 4 (Speed): select Delta and submit -> straight to Stage 5/5.
      await tester.tap(find.text('Delta'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('daily_submit_button')));
      await tester.pump();
      expect(find.textContaining('Stage 5/5'), findsOneWidget);

      // Stage 5 (last online stage): button says 'Finish Daily Quest', disabled until selected.
      final lastSubmitBtn =
          tester.widget<PixelButton>(find.byKey(const Key('daily_submit_button')));
      expect(lastSubmitBtn.label, 'Finish Daily Quest');
      expect(lastSubmitBtn.onPressed, isNull);

      await tester.tap(find.text('Alpha'));
      await tester.pump();

      // First submit attempt fails -> error shown, stage stays locked, timer does NOT restart, Finish button retries.
      await tester.tap(find.byKey(const Key('daily_submit_button')));
      await tester.pumpAndSettle();

      expect(cloudRepo.submitCallCount, 1);
      expect(find.textContaining('Simulated network outage'), findsOneWidget);
      expect(find.byKey(const Key('daily_next_button')), findsOneWidget);
      expect(find.text('Finish Daily Quest'), findsOneWidget);

      // Advance clock 5 seconds -> timer must NOT tick down or restart after failure.
      final secondsTextBefore = find.text('20s').evaluate().length;
      for (var i = 0; i < 20; i++) {
        now = now.add(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(find.text('20s').evaluate().length, secondsTextBefore);
      expect(find.byKey(const Key('daily_time_up_banner')), findsNothing);

      // Retry submission -> succeeds cleanly with exact recorded selections and timings!
      await tester.tap(find.byKey(const Key('daily_next_button')));
      await tester.pumpAndSettle();

      expect(cloudRepo.submitCallCount, 2);
      expect(find.byKey(const Key('daily_result_panel')), findsOneWidget);
      // Original indexes: Gamma=2, Beta=1, skipped=null, Delta=3, Alpha=0
      expect(cloudRepo.lastSubmittedIndexes, const [2, 1, null, 3, 0]);
      expect(cloudRepo.lastSubmittedMs![0], 7000);
      expect(cloudRepo.lastSubmittedMs![1], 20000);
      expect(cloudRepo.lastSubmittedMs![2], 20000);
    });

    testWidgets(
        'leaving mid-question with a selection restores selection before timeout and counts it after timeout (offline and online)',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var now = DateTime.utc(2026, 12, 31, 6, 0, 0);
      final offlineStore = FakeDemoStore();
      final questionRepo = FakeQuestionRepository()..seedWith(_offlineBank());

      Future<ProviderContainer> mountOffline() async {
        final c = ProviderContainer(
          overrides: [
            isSupabaseConfiguredProvider.overrideWithValue(false),
            questionRepositoryProvider.overrideWithValue(questionRepo),
            authRepositoryProvider.overrideWithValue(LocalAuthRepository()),
            dailyQuestStoreProvider.overrideWithValue(offlineStore),
            dailyQuestNowProvider.overrideWithValue(() => now),
          ],
        );
        addTearDown(c.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: c,
            child: MaterialApp(
              theme: PixelTheme.light(),
              home: DailyQuestView(key: UniqueKey()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        return c;
      }

      // 1) Offline: select 'Right Choice' at t = 3s, leave, return at t = 8s -> same selection, 12s left.
      await mountOffline();
      await tester.tap(find.byKey(const Key('daily_start_button')));
      await tester.pump();
      now = now.add(const Duration(seconds: 3));
      await tester.tap(find.text('Right Choice'));
      await tester.pump();

      // Leave and return after 5 more seconds (t = 8s -> 12s left).
      now = now.add(const Duration(seconds: 5));
      await mountOffline();
      expect(find.text('12s'), findsOneWidget);
      final selectedTiles = [
        for (var i = 0; i < 4; i++)
          tester.widget<PixelOptionTile>(find.byKey(Key('daily_option_$i'))),
      ].where((t) => t.selected).toList();
      expect(selectedTiles, hasLength(1));
      expect(selectedTiles.single.text, 'Right Choice');

      // Leave again and return after time expires (t = 25s) -> saved selection is counted (1000 pts)!
      now = now.add(const Duration(seconds: 17));
      await mountOffline();
      expect(find.text('TIME UP · +1000 PTS'), findsOneWidget);
      expect(find.byKey(const Key('daily_next_button')), findsOneWidget);

      // 2) Online: select 'Beta', leave, return after timeout -> 'TIME UP · ANSWER SAVED'.
      var cloudNow = DateTime.utc(2026, 12, 31, 6, 0, 0);
      final cloudStore = FakeDemoStore();
      Future<void> mountOnline() async {
        final cloudRepo = _FakeCloudDailyQuestRepository(
          questionRepository: questionRepo,
          store: cloudStore,
          cloudQuest: _cloudQuest(),
        );
        final c = ProviderContainer(
          overrides: [
            isSupabaseConfiguredProvider.overrideWithValue(false),
            questionRepositoryProvider.overrideWithValue(questionRepo),
            authRepositoryProvider.overrideWithValue(LocalAuthRepository()),
            dailyQuestStoreProvider.overrideWithValue(cloudStore),
            dailyQuestRepositoryProvider.overrideWithValue(cloudRepo),
            dailyQuestNowProvider.overrideWithValue(() => cloudNow),
          ],
        );
        addTearDown(c.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: c,
            child: MaterialApp(
              theme: PixelTheme.light(),
              home: DailyQuestView(key: UniqueKey()),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await mountOnline();
      await tester.tap(find.byKey(const Key('daily_start_button')));
      await tester.pump();
      await tester.tap(find.text('Beta'));
      await tester.pump();

      cloudNow = cloudNow.add(const Duration(seconds: 25));
      await mountOnline();
      expect(find.text('TIME UP · ANSWER SAVED'), findsOneWidget);
      expect(find.byKey(const Key('daily_next_button')), findsOneWidget);
    });

    testWidgets(
        'legacy saved progress from previous version still restores cleanly',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final now = DateTime.utc(2026, 12, 31, 6, 0, 10);
      final store = FakeDemoStore();
      final questionRepo = FakeQuestionRepository()..seedWith(_offlineBank());
      final tmpRepo = DailyQuestRepository(questionRepository: questionRepo, store: store);
      final quest = (await tmpRepo.loadQuest(now: now, scopeId: UserScope.guestScopeId)).quest;

      // Plant a progress JSON matching the exact schema saved by previous version (a8d6535).
      await store.writeJson(UserScope.dailyQuestKey(UserScope.guestScopeId), {
        'results': <String, dynamic>{},
        'stats': const DailyQuestStats().toJson(),
        'in_progress': {
          'quest_date': quest.questDate,
          'quest_number': quest.questNumber,
          'is_cloud': false,
          'question_ids': [for (final dq in quest.questions) dq.question.id],
          'current_stage_index': 1,
          'stage_started_at': DateTime.utc(2026, 12, 31, 6, 0, 0).toIso8601String(),
          'stage_locked': false,
          'selected_answers': [0, null, null, null, null],
          'per_question_ms': [3000, 0, 0, 0, 0],
          'live_tiles': ['G', null, null, null, null],
          'running_score': 1425,
          'last_stage_points': 0,
        },
      });

      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(questionRepo),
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

      expect(find.textContaining('Stage 2/5'), findsOneWidget);
      expect(find.text('10s'), findsOneWidget);
      expect(find.byKey(const Key('daily_submit_button')), findsOneWidget);
    });

    testWidgets(
        'double-clicking Submit and submitting right at timeout boundary record only one answer',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var now = DateTime.utc(2026, 12, 31, 6, 0, 0);
      final store = FakeDemoStore();
      final questionRepo = FakeQuestionRepository()..seedWith(_offlineBank());
      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(questionRepo),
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

      // Stage 1: select 'Right Choice' and fire Submit twice before pumping -> scored only once.
      await tester.tap(find.text('Right Choice'));
      await tester.pump();
      final submitBtn = tester.widget<PixelButton>(find.byKey(const Key('daily_submit_button')));
      submitBtn.onPressed!();
      submitBtn.onPressed!();
      await tester.pump();

      final afterDoubleSubmit = container
          .read(dailyQuestRepositoryProvider)
          .getInProgress('2026-12-31', scopeId: UserScope.guestScopeId)!;
      // 1500 pts max for stage 1 (cannot be double-counted to 3000!).
      expect(afterDoubleSubmit.runningScore, 1500);

      // Stage 2: advance wall-clock right to the 20s limit before timer tick fires, then press Submit + tick.
      await tester.tap(find.byKey(const Key('daily_next_button')));
      await tester.pump();
      await tester.tap(find.text('Right Choice'));
      await tester.pump();
      now = now.add(const Duration(seconds: 20));
      await tester.tap(find.byKey(const Key('daily_submit_button')));
      await tester.pump(const Duration(milliseconds: 250));

      // Counted once as timed out (1000 pts, not double-counted to 2500 or 3500).
      expect(find.text('TIME UP · +1000 PTS'), findsOneWidget);
      final afterBoundary = container
          .read(dailyQuestRepositoryProvider)
          .getInProgress('2026-12-31', scopeId: UserScope.guestScopeId)!;
      expect(afterBoundary.runningScore, 2500);
      expect(afterBoundary.perQuestionMs[1], 20000);
    });
  });
}
