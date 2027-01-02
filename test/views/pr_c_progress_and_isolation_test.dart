import 'package:eduquest/app/eduquest_app.dart';
import 'package:eduquest/data/local/demo_store.dart';
import 'package:eduquest/data/local/user_scope.dart';
import 'package:eduquest/data/repositories/auth_repository.dart';
import 'package:eduquest/data/repositories/daily_quest_repository.dart';
import 'package:eduquest/data/repositories/quiz_repository.dart';
import 'package:eduquest/models/app_user.dart';
import 'package:eduquest/models/daily_quest.dart';
import 'package:eduquest/models/question.dart';
import 'package:eduquest/models/quiz_attempt.dart';
import 'package:eduquest/models/user_profile.dart';
import 'package:eduquest/providers/attempts_provider.dart';
import 'package:eduquest/providers/auth_provider.dart';
import 'package:eduquest/providers/daily_quest_providers.dart';
import 'package:eduquest/providers/profile_provider.dart';
import 'package:eduquest/providers/repository_providers.dart';
import 'package:eduquest/theme/pixel_theme.dart';
import 'package:eduquest/views/daily/daily_quest_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_repositories.dart';

List<Question> _dailyBank() => [
      for (var i = 0; i < 8; i++)
        Question(
          id: 'dq-c-$i',
          category: 'Computing Basics',
          text: 'Daily C question $i?',
          options: const ['Right Answer', 'Option B', 'Option C', 'Option D'],
          correctIndex: 0,
          explanation: 'Option A is correct.',
        ),
    ];

void main() {
  group('PR C Fix 6: Daily Quest saves progress, enforces wall-clock timer, and isolates days', () {
    testWidgets(
        'start screen waits before timer, in-app leave warns, leaving after lock resumes on next stage, and leaving mid-question enforces wall-clock expiry',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var currentNow = DateTime.utc(2026, 12, 31, 6, 0, 0);
      final dailyStore = FakeDemoStore();
      final questionRepo = FakeQuestionRepository()..seedWith(_dailyBank());

      Future<ProviderContainer> mountDaily() async {
        final container = ProviderContainer(
          overrides: [
            isSupabaseConfiguredProvider.overrideWithValue(false),
            questionRepositoryProvider.overrideWithValue(questionRepo),
            authRepositoryProvider.overrideWithValue(LocalAuthRepository()),
            dailyQuestStoreProvider.overrideWithValue(dailyStore),
            dailyQuestNowProvider.overrideWithValue(() => currentNow),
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
        return container;
      }

      // 1. Fresh Daily Quest shows start screen before starting timer.
      await mountDaily();
      expect(find.byKey(const Key('daily_start_panel')), findsOneWidget);
      expect(find.byKey(const Key('daily_start_button')), findsOneWidget);

      await tester.tap(find.byKey(const Key('daily_start_button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Stage 1/5'), findsOneWidget);

      // Lock Stage 1 answer.
      await tester.tap(find.byKey(const Key('daily_option_0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('daily_submit_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('daily_next_button')), findsOneWidget);

      // Tap back -> in-app exit dialog appears with required warning text.
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(
        find.text('Your progress is saved. The timer for this question keeps running.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Stay'));
      await tester.pumpAndSettle();

      // Simulate browser refresh / reopen AFTER locking Stage 1 -> resumes at Stage 2!
      currentNow = currentNow.add(const Duration(seconds: 5));
      await mountDaily();
      expect(find.textContaining('Stage 2/5'), findsOneWidget);
      expect(find.byKey(const Key('daily_start_panel')), findsNothing);

      // Simulate leaving MID-Stage 2 for 25 seconds (> 20s stage limit) -> resumes timed out!
      currentNow = currentNow.add(const Duration(seconds: 25));
      await mountDaily();
      expect(find.textContaining('Stage 2/5'), findsOneWidget);
      expect(find.textContaining('TIME UP'), findsOneWidget);
      expect(find.byKey(const Key('daily_next_button')), findsOneWidget);

      // Advance through stages 3, 4, 5 and finish -> cannot be replayed.
      await tester.tap(find.byKey(const Key('daily_next_button')));
      await tester.pumpAndSettle();
      for (var s = 2; s < 5; s++) {
        await tester.ensureVisible(find.byKey(const Key('daily_option_0')));
        await tester.tap(find.byKey(const Key('daily_option_0')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('daily_submit_button')));
        await tester.tap(find.byKey(const Key('daily_submit_button')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('daily_next_button')));
        await tester.tap(find.byKey(const Key('daily_next_button')));
        await tester.pumpAndSettle();
      }
      expect(find.byKey(const Key('daily_result_panel')), findsOneWidget);

      // Re-mounting after finish still shows final result (cannot replay).
      await mountDaily();
      expect(find.byKey(const Key('daily_result_panel')), findsOneWidget);
    });

    test('yesterday in-progress record does not affect today quest, and legacy v1 key is ignored',
        () async {
      final store = FakeDemoStore();
      // Plant legacy unowned v1 key (must NOT be deleted and must NOT be shown).
      await store.writeJson('daily_quest_state_v1', {
        'results': {
          '2026-12-31': {
            'quest_date': '2026-12-31',
            'quest_number': 31,
            'title': 'Legacy Result',
            'result_tiles': 'GGGGG',
            'correct': 5,
            'total': 5,
            'score': 9000,
            'elapsed_ms': 5000,
            'streak_after': 9,
            'completed_at': '2026-12-31T00:00:00Z',
          },
        },
      });

      final repo = DailyQuestRepository(
        questionRepository: FakeQuestionRepository()..seedWith(_dailyBank()),
        store: store,
      );

      // Save yesterday's unfinished progress for guest.
      await repo.saveInProgress(
        DailyQuestProgress(
          questDate: '2026-12-30',
          questNumber: 30,
          isCloud: false,
          currentStageIndex: 3,
          stageStartedAt: DateTime.utc(2026, 12, 30, 4, 0),
          stageLocked: false,
          selectedAnswers: const [0, 0, 0, null, null],
          perQuestionMs: const [2000, 2000, 2000, 0, 0],
          liveTiles: const [DailyTile.fastCorrect, DailyTile.fastCorrect, DailyTile.fastCorrect, null, null],
          runningScore: 4000,
        ),
        scopeId: UserScope.guestScopeId,
      );

      final todayBundle = await repo.loadQuest(
        now: DateTime.utc(2026, 12, 31, 6, 0),
        scopeId: UserScope.guestScopeId,
      );
      expect(todayBundle.existingResult, isNull);
      expect(todayBundle.inProgress, isNull);
      // Legacy unowned key stays untouched on disk.
      expect(store.read('daily_quest_state_v1'), isNotNull);
    });

    testWidgets(
        'cloud progress is not restored into a mismatched local fallback quest, stays intact on disk, and offers Retry',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime.utc(2026, 12, 31, 6, 0, 0);
      final dailyStore = FakeDemoStore();
      final questionRepo = FakeQuestionRepository()..seedWith(_dailyBank());
      final dailyRepo = DailyQuestRepository(
        questionRepository: questionRepo,
        store: dailyStore,
      );

      // Save an in-progress CLOUD quest for today with cloud question IDs.
      await dailyRepo.saveInProgress(
        DailyQuestProgress(
          questDate: '2026-12-31',
          questNumber: 31,
          isCloud: true,
          questionIds: const ['cloud-q1', 'cloud-q2', 'cloud-q3', 'cloud-q4', 'cloud-q5'],
          currentStageIndex: 2,
          stageStartedAt: now.subtract(const Duration(seconds: 4)),
          stageLocked: false,
          selectedAnswers: const [1, 2, null, null, null],
          perQuestionMs: const [3000, 4000, 0, 0, 0],
          liveTiles: const [DailyTile.fastCorrect, DailyTile.correct, null, null, null],
          runningScore: 2600,
        ),
        scopeId: UserScope.guestScopeId,
      );

      // Now DailyQuestView loads the LOCAL fallback quest for 2026-12-31.
      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(questionRepo),
          authRepositoryProvider.overrideWithValue(LocalAuthRepository()),
          dailyQuestStoreProvider.overrideWithValue(dailyStore),
          dailyQuestNowProvider.overrideWithValue(() => now),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PixelTheme.light(),
            home: const DailyQuestView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Must NOT restore cloud answers into local questions, and must offer Retry.
      expect(find.byKey(const Key('daily_progress_mismatch_banner')), findsOneWidget);
      expect(find.byKey(const Key('daily_mismatch_retry_button')), findsOneWidget);
      expect(find.byKey(const Key('daily_start_panel')), findsNothing);
      expect(find.textContaining('Stage 3/5'), findsNothing);

      // Saved cloud progress record must remain untouched on disk!
      final preserved = dailyRepo.getInProgress('2026-12-31', scopeId: UserScope.guestScopeId);
      expect(preserved, isNotNull);
      expect(preserved!.isCloud, isTrue);
      expect(preserved.questionIds, const ['cloud-q1', 'cloud-q2', 'cloud-q3', 'cloud-q4', 'cloud-q5']);
      expect(preserved.currentStageIndex, 2);
      expect(preserved.runningScore, 2600);
    });

    testWidgets(
        'offline progress followed by an online cloud quest offers Start online quest and replaces offline record only after pressing Start Daily Quest',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime.utc(2026, 12, 31, 6, 0, 0);
      final dailyStore = FakeDemoStore();
      final questionRepo = FakeQuestionRepository()..seedWith(_dailyBank());
      final dailyRepo = DailyQuestRepository(
        questionRepository: questionRepo,
        store: dailyStore,
      );

      // Save an unfinished OFFLINE run from when cloud failed earlier today.
      await dailyRepo.saveInProgress(
        DailyQuestProgress(
          questDate: '2026-12-31',
          questNumber: 31,
          isCloud: false,
          questionIds: const ['dq-c-0', 'dq-c-1', 'dq-c-2', 'dq-c-3', 'dq-c-4'],
          currentStageIndex: 1,
          stageStartedAt: now.subtract(const Duration(seconds: 5)),
          stageLocked: false,
          selectedAnswers: const [0, null, null, null, null],
          perQuestionMs: const [2500, 0, 0, 0, 0],
          liveTiles: const [DailyTile.fastCorrect, null, null, null, null],
          runningScore: 1400,
        ),
        scopeId: UserScope.guestScopeId,
      );

      final cloudQuest = DailyQuest(
        questDate: '2026-12-31',
        questNumber: 31,
        title: 'Daily Quest #31',
        isCloud: true,
        questions: [
          for (var i = 0; i < 5; i++)
            DailyQuestQuestion(
              question: Question(
                id: 'cloud-q$i',
                category: 'Computing Basics',
                text: 'Cloud Q$i?',
                options: const ['Alpha', 'Beta', 'Gamma', 'Delta'],
                correctIndex: 0,
                explanation: '',
              ),
              stage: DailyStage.forIndex(i),
              timeLimitSec: DailyStage.forIndex(i).timeLimitSec,
              multiplier: DailyStage.forIndex(i).multiplier,
            ),
        ],
      );

      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(questionRepo),
          authRepositoryProvider.overrideWithValue(LocalAuthRepository()),
          dailyQuestStoreProvider.overrideWithValue(dailyStore),
          dailyQuestNowProvider.overrideWithValue(() => now),
          todayDailyQuestProvider.overrideWith(
            (ref) async => (quest: cloudQuest, existingResult: null, inProgress: null),
          ),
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

      // Offers "Start online quest" (not the offline Retry lockout).
      expect(find.byKey(const Key('daily_progress_mismatch_banner')), findsOneWidget);
      expect(find.byKey(const Key('daily_start_online_quest_button')), findsOneWidget);
      expect(find.text('Start online quest'), findsOneWidget);
      expect(find.byKey(const Key('daily_mismatch_retry_button')), findsNothing);

      // Tapping "Start online quest" opens the normal start screen while keeping
      // the offline record intact until the student actually starts.
      await tester.tap(find.byKey(const Key('daily_start_online_quest_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('daily_start_panel')), findsOneWidget);
      expect(find.byKey(const Key('daily_start_button')), findsOneWidget);
      final beforeStart = container
          .read(dailyQuestRepositoryProvider)
          .getInProgress('2026-12-31', scopeId: UserScope.guestScopeId);
      expect(beforeStart, isNotNull);
      expect(beforeStart!.isCloud, isFalse);
      expect(beforeStart.questionIds, const ['dq-c-0', 'dq-c-1', 'dq-c-2', 'dq-c-3', 'dq-c-4']);
      expect(beforeStart.runningScore, 1400);

      // Pressing Start Daily Quest starts the online quest and replaces the record on disk.
      await tester.tap(find.byKey(const Key('daily_start_button')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Stage 1/5'), findsOneWidget);
      expect(find.text('Cloud Q0?'), findsOneWidget);
      final afterStart = DailyQuestRepository(
        questionRepository: questionRepo,
        store: dailyStore,
      ).getInProgress('2026-12-31', scopeId: UserScope.guestScopeId);
      expect(afterStart, isNotNull);
      expect(afterStart!.isCloud, isTrue);
      expect(afterStart.questionIds, const ['cloud-q0', 'cloud-q1', 'cloud-q2', 'cloud-q3', 'cloud-q4']);
      expect(afterStart.currentStageIndex, 0);
    });

    testWidgets(
        'going back from Start online quest without starting leaves the offline record unchanged',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime.utc(2026, 12, 31, 6, 0, 0);
      final dailyStore = FakeDemoStore();
      final questionRepo = FakeQuestionRepository()..seedWith(_dailyBank());
      final dailyRepo = DailyQuestRepository(
        questionRepository: questionRepo,
        store: dailyStore,
      );

      await dailyRepo.saveInProgress(
        DailyQuestProgress(
          questDate: '2026-12-31',
          questNumber: 31,
          isCloud: false,
          questionIds: const ['dq-c-0', 'dq-c-1', 'dq-c-2', 'dq-c-3', 'dq-c-4'],
          currentStageIndex: 2,
          stageStartedAt: now.subtract(const Duration(seconds: 6)),
          stageLocked: true,
          selectedAnswers: const [0, 0, 0, null, null],
          perQuestionMs: const [2000, 2500, 3000, 0, 0],
          liveTiles: const [DailyTile.fastCorrect, DailyTile.fastCorrect, DailyTile.correct, null, null],
          runningScore: 3900,
        ),
        scopeId: UserScope.guestScopeId,
      );

      final cloudQuest = DailyQuest(
        questDate: '2026-12-31',
        questNumber: 31,
        title: 'Daily Quest #31',
        isCloud: true,
        questions: [
          for (var i = 0; i < 5; i++)
            DailyQuestQuestion(
              question: Question(
                id: 'cloud-q$i',
                category: 'Computing Basics',
                text: 'Cloud Q$i?',
                options: const ['Alpha', 'Beta', 'Gamma', 'Delta'],
                correctIndex: 0,
                explanation: '',
              ),
              stage: DailyStage.forIndex(i),
              timeLimitSec: DailyStage.forIndex(i).timeLimitSec,
              multiplier: DailyStage.forIndex(i).multiplier,
            ),
        ],
      );

      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(questionRepo),
          authRepositoryProvider.overrideWithValue(LocalAuthRepository()),
          dailyQuestStoreProvider.overrideWithValue(dailyStore),
          dailyQuestNowProvider.overrideWithValue(() => now),
          todayDailyQuestProvider.overrideWith(
            (ref) async => (quest: cloudQuest, existingResult: null, inProgress: null),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PixelTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => DailyQuestView(key: UniqueKey()),
                      ),
                    ),
                    child: const Text('Open Daily'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Daily'));
      await tester.pumpAndSettle();

      // Open the normal start screen via "Start online quest", then press Back
      // without clicking "Start Daily Quest".
      await tester.tap(find.byKey(const Key('daily_start_online_quest_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('daily_start_panel')), findsOneWidget);

      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Open Daily'), findsOneWidget);

      // Offline progress record on disk must remain completely unchanged.
      final preserved = DailyQuestRepository(
        questionRepository: questionRepo,
        store: dailyStore,
      ).getInProgress('2026-12-31', scopeId: UserScope.guestScopeId);
      expect(preserved, isNotNull);
      expect(preserved!.isCloud, isFalse);
      expect(preserved.questionIds, const ['dq-c-0', 'dq-c-1', 'dq-c-2', 'dq-c-3', 'dq-c-4']);
      expect(preserved.currentStageIndex, 2);
      expect(preserved.stageLocked, isTrue);
      expect(preserved.runningScore, 3900);
    });
  });

  group('PR C Fix 7: Progress is strictly isolated per user on a shared device', () {
    testWidgets(
        'Student A earns XP & attempts -> Guest & Student B see clean 0 XP/0 attempts -> Student A signs back in and gets A progress back without refresh',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final questionRepo = FakeQuestionRepository()..seedWith(_dailyBank());
      final attemptRepo = FakeAttemptRepository();
      final profileRepo = FakeProfileRepository();
      final dailyStore = FakeDemoStore();
      final authRepo = LocalAuthRepository();
      final quizRepo = LocalQuizRepository(authRepository: authRepo);

      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(questionRepo),
          attemptRepositoryProvider.overrideWithValue(attemptRepo),
          profileRepositoryProvider.overrideWithValue(profileRepo),
          dailyQuestStoreProvider.overrideWithValue(dailyStore),
          authRepositoryProvider.overrideWithValue(authRepo),
          quizRepositoryProvider.overrideWithValue(quizRepo),
          dailyQuestNowProvider.overrideWithValue(() => DateTime.utc(2026, 12, 31, 6, 0)),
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

      // 1. Student A (Demo Student) signs in, earns 40 XP + 1 attempt + finishes Daily Quest.
      await tester.tap(find.text('Demo Student'));
      await tester.pumpAndSettle();
      expect(find.text('0 XP'), findsOneWidget);

      container.read(profileProvider.notifier).applyQuizResult(
            xpEarned: 40,
            percent: 80,
            activityTime: DateTime(2026, 12, 31),
          );
      container.read(attemptsProvider.notifier).addAttempt(
            QuizAttempt(
              id: 'att-a-1',
              date: DateTime(2026, 12, 31),
              category: 'Science',
              correct: 4,
              incorrect: 1,
              skipped: 0,
              total: 5,
              xpEarned: 40,
            ),
          );
      await container.read(authProvider.notifier).syncStats(
            xp: 40,
            streak: 1,
            lastActiveDate: DateTime(2026, 12, 31),
            highScorePercent: 80,
          );
      await tester.pumpAndSettle();

      expect(find.text('40 XP'), findsOneWidget);
      expect(find.text('1 Day'), findsOneWidget);

      // Student A signs out.
      await container.read(authProvider.notifier).signOut();
      await tester.pumpAndSettle();

      // 2. Guest enters Offline Practice -> sees 0 XP, 0 Days, 0 attempts (NOT Student A's!).
      await tester.ensureVisible(find.text('Continue Offline Practice'));
      await tester.tap(find.text('Continue Offline Practice'));
      await tester.pumpAndSettle();

      expect(find.text('0 XP'), findsOneWidget);
      expect(find.text('0 Days'), findsOneWidget);
      expect(container.read(attemptsProvider), isEmpty);

      // Guest signs out.
      await container.read(authProvider.notifier).signOut();
      await tester.pumpAndSettle();

      // 3. Student B creates account -> sees 0 XP, earns 20 XP -> never includes Student A's 40 XP!
      await container.read(authProvider.notifier).signUp(
            email: 'studentb@eduquest.demo',
            password: 'password123',
            displayName: 'Student B',
            role: UserRole.student,
          );
      await tester.pumpAndSettle();

      expect(find.text('0 XP'), findsOneWidget);
      expect(container.read(attemptsProvider), isEmpty);

      container.read(profileProvider.notifier).applyQuizResult(
            xpEarned: 20,
            percent: 60,
            activityTime: DateTime(2026, 12, 31),
          );
      await container.read(authProvider.notifier).syncStats(
            xp: 20,
            streak: 1,
            lastActiveDate: DateTime(2026, 12, 31),
            highScorePercent: 60,
          );
      await tester.pumpAndSettle();
      expect(find.text('20 XP'), findsOneWidget);

      // Reset My Stats as Student B affects ONLY Student B.
      container.read(profileProvider.notifier).reset();
      await container.read(authProvider.notifier).syncStats(
            xp: 0,
            streak: 0,
            lastActiveDate: null,
            highScorePercent: 0,
          );
      await tester.pumpAndSettle();
      expect(find.text('0 XP'), findsOneWidget);

      // 4. Student A signs back in -> A's 40 XP, 1 Day streak, and attempt are intact without refresh!
      await container.read(authProvider.notifier).signOut();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Demo Student'));
      await tester.pumpAndSettle();

      expect(find.text('40 XP'), findsOneWidget);
      expect(find.text('1 Day'), findsOneWidget);
      expect(container.read(attemptsProvider), hasLength(1));

      // Verify My Attempts tab shows A's attempt.
      await tester.tap(find.text('Rankings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('My Attempts'));
      await tester.pumpAndSettle();
      expect(find.text('4/5 correct'), findsOneWidget);
    });

    test('Reset demo data clears demo/guest scopes without touching cloud user IDs', () async {
      final profileRepo = FakeProfileRepository();
      final attemptRepo = FakeAttemptRepository();
      final dailyStore = FakeDemoStore();
      final dailyRepo = DailyQuestRepository(
        questionRepository: FakeQuestionRepository()..seedWith(_dailyBank()),
        store: dailyStore,
      );

      // Seed both a demo user and a cloud UUID user.
      await profileRepo.saveForUser('student-demo-1', UserProfile(name: 'Demo', xp: 80));
      await profileRepo.saveForUser('cloud-uuid-999', UserProfile(name: 'Cloud', xp: 500));
      await attemptRepo.addForUser(
        'student-demo-1',
        QuizAttempt(
          id: 'd1',
          date: DateTime(2026, 12, 31),
          category: 'Science',
          correct: 5,
          incorrect: 0,
          skipped: 0,
          total: 5,
          xpEarned: 100,
        ),
      );
      await attemptRepo.addForUser(
        'cloud-uuid-999',
        QuizAttempt(
          id: 'c1',
          date: DateTime(2026, 12, 31),
          category: 'Science',
          correct: 5,
          incorrect: 0,
          skipped: 0,
          total: 5,
          xpEarned: 100,
        ),
      );
      final q = (await dailyRepo.loadQuest(
        now: DateTime.utc(2026, 12, 31, 6, 0),
        scopeId: 'cloud-uuid-999',
      ))
          .quest;
      await dailyRepo.submitAttempt(
        quest: q,
        selectedIndexes: const [0, 0, 0, 0, 0],
        perQuestionMs: const [2000, 2000, 2000, 2000, 2000],
        scopeId: 'cloud-uuid-999',
      );
      await dailyRepo.submitAttempt(
        quest: q,
        selectedIndexes: const [0, 0, 0, 0, 0],
        perQuestionMs: const [2000, 2000, 2000, 2000, 2000],
        scopeId: 'student-demo-1',
      );

      // Clear demo + guest only.
      const demoIds = ['guest', 'student-demo-1', 'teacher-demo-1'];
      await profileRepo.clearForUsers(demoIds);
      await attemptRepo.clearForUsers(demoIds);
      await dailyRepo.clearForUsers(demoIds);

      expect(profileRepo.getForUser('student-demo-1'), isNull);
      expect(attemptRepo.getAllForUser('student-demo-1'), isEmpty);
      expect(dailyRepo.getSavedResult('2026-12-31', scopeId: 'student-demo-1'), isNull);

      // Cloud user's data is completely untouched!
      expect(profileRepo.getForUser('cloud-uuid-999')?.xp, 500);
      expect(attemptRepo.getAllForUser('cloud-uuid-999'), hasLength(1));
      expect(dailyRepo.getSavedResult('2026-12-31', scopeId: 'cloud-uuid-999'), isNotNull);
    });

    test('signed-in cloud user sees XP and streak from AppUser, not local storage', () async {
      final profileRepo = FakeProfileRepository();
      // Plant conflicting local stats under the same cloud user ID and guest scope.
      await profileRepo.saveForUser(
        'cloud-user-42',
        UserProfile(name: 'Stale Local Name', xp: 15, streak: 1, highScorePercent: 20),
      );
      await profileRepo.saveForUser(
        UserScope.guestScopeId,
        UserProfile(name: 'Guest Player', xp: 90, streak: 2, highScorePercent: 60),
      );

      final cloudAuth = _FakeCloudAuthRepository(
        initialUser: AppUser(
          id: 'cloud-user-42',
          email: 'alice@school.edu',
          displayName: 'Alice Cloud',
          role: UserRole.student,
          xp: 450,
          streak: 7,
          highScorePercent: 95,
        ),
      );

      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(true),
          profileRepositoryProvider.overrideWithValue(profileRepo),
          authRepositoryProvider.overrideWithValue(cloudAuth),
        ],
      );
      addTearDown(container.dispose);

      // Cloud profile must reflect server AppUser stats, NOT stale local storage (15 XP / 1 streak).
      final cloudProfile = container.read(profileProvider);
      expect(cloudProfile.name, 'Alice Cloud');
      expect(cloudProfile.xp, 450);
      expect(cloudProfile.streak, 7);
      expect(cloudProfile.highScorePercent, 95);

      // When server refreshes Alice's stats, profileProvider updates reactively
      // to server AppUser stats rather than the client-passed local numbers.
      cloudAuth.serverUser = cloudAuth.serverUser.copyWith(xp: 520, streak: 8);
      await container.read(authProvider.notifier).syncStats(
            xp: 999,
            streak: 99,
            highScorePercent: 100,
          );
      final refreshed = container.read(profileProvider);
      expect(refreshed.xp, 520);
      expect(refreshed.streak, 8);

      // Signing out to guest switches back to guest local stats (not Alice's server stats).
      await container.read(authProvider.notifier).signOut();
      final guestProfile = container.read(profileProvider);
      expect(guestProfile.xp, 90);
      expect(guestProfile.streak, 2);
    });
  });
}

class _FakeCloudAuthRepository implements AuthRepository {
  _FakeCloudAuthRepository({required AppUser initialUser}) : serverUser = initialUser;

  AppUser serverUser;
  bool _signedIn = true;

  @override
  AppUser? get currentUser => _signedIn ? serverUser : null;

  @override
  bool get hasPendingSession => false;

  @override
  Future<AppUser?> restoreSession() async => _signedIn ? serverUser : null;

  @override
  Stream<AppUser?> authStateChanges() => const Stream.empty();

  @override
  Future<AppUser> signIn({required String email, required String password}) async {
    _signedIn = true;
    return serverUser;
  }

  @override
  Future<AppUser> signUp({
    required String email,
    required String password,
    required String displayName,
    required UserRole role,
  }) async {
    _signedIn = true;
    return serverUser;
  }

  @override
  Future<void> signInWithGoogle() async {}

  @override
  Future<void> signOut() async {
    _signedIn = false;
  }

  @override
  Future<AppUser> continueAsGuestStudent() async {
    _signedIn = false;
    return const AppUser(
      id: 'guest',
      email: 'guest@local.eduquest',
      displayName: 'Player',
      role: UserRole.student,
      isGuest: true,
    );
  }

  @override
  Future<AppUser?> updateProfileStats({
    required int xp,
    required int streak,
    DateTime? lastActiveDate,
    required double highScorePercent,
  }) async {
    // Cloud mode returns server-authoritative AppUser stats, ignoring client values.
    return _signedIn ? serverUser : null;
  }

  @override
  List<AppUser> getAllUsersSync() => _signedIn ? [serverUser] : const [];
}
