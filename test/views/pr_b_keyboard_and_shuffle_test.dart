import 'dart:math';

import 'package:eduquest/data/repositories/auth_repository.dart';
import 'package:eduquest/data/repositories/live_room_repository.dart';
import 'package:eduquest/data/repositories/quiz_repository.dart';
import 'package:eduquest/models/live_room.dart';
import 'package:eduquest/models/question.dart';
import 'package:eduquest/providers/auth_provider.dart';
import 'package:eduquest/providers/daily_quest_providers.dart';
import 'package:eduquest/providers/live_room_providers.dart';
import 'package:eduquest/providers/quiz_providers.dart';
import 'package:eduquest/providers/repository_providers.dart';
import 'package:eduquest/theme/pixel_theme.dart';
import 'package:eduquest/views/daily/daily_quest_view.dart';
import 'package:eduquest/views/game_night/live_room_view.dart';
import 'package:eduquest/views/quiz_view.dart';
import 'package:eduquest/views/teacher/quiz_analytics_view.dart';
import 'package:eduquest/widgets/pixel/pixel_option_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_repositories.dart';

List<Question> _soloBank() => [
      for (var i = 0; i < 5; i++)
        Question(
          id: 'solo-$i',
          category: 'Science',
          text: 'Solo question $i?',
          options: ['Right $i', 'WrongA $i', 'WrongB $i', 'WrongC $i'],
          correctIndex: 0,
          explanation: 'Right $i is correct.',
        ),
    ];

void main() {
  group('PR B Fix 4: Keyboard navigation & shortcuts across all 3 modes', () {
    testWidgets('Solo quiz supports Tab + Enter, ignores keys once locked, and exposes focus/semantics',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final questionRepo = FakeQuestionRepository()..seedWith(_soloBank());
      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(questionRepo),
          attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
          authRepositoryProvider.overrideWithValue(LocalAuthRepository()),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PixelTheme.light(),
            home: const Scaffold(body: QuizView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tab until the first option tile gets focus, then activate with Enter.
      final firstTile = find.byKey(const Key('quiz_option_0'));
      expect(firstTile, findsOneWidget);
      final firstTileWidget = tester.widget<PixelOptionTile>(firstTile);
      expect(firstTileWidget.letter, 'A');

      for (var i = 0; i < 10; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final primary = FocusManager.instance.primaryFocus;
        if (primary != null &&
            find.descendant(
              of: firstTile,
              matching: find.byWidgetPredicate((w) => w == primary.context?.widget),
            ).evaluate().isNotEmpty) {
          break;
        }
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      // Solo quiz locks immediately after first selection and shows Next Question.
      expect(find.text('Next Question'), findsOneWidget);
      final lockedFirst = tester.widget<PixelOptionTile>(firstTile);
      expect(lockedFirst.selected, isTrue);
      expect(lockedFirst.enabled, isFalse);

      // Pressing another shortcut key while locked must NOT change selection.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
      await tester.pumpAndSettle();
      expect(tester.widget<PixelOptionTile>(firstTile).selected, isTrue);
      expect(tester.widget<PixelOptionTile>(find.byKey(const Key('quiz_option_1'))).selected, isFalse);
    });

    testWidgets('Daily Quest responds to letter key B by display position and ignores keys once locked',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final questionRepo = FakeQuestionRepository()..seedWith(_soloBank());
      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(questionRepo),
          dailyQuestNowProvider.overrideWithValue(() => DateTime.utc(2026, 12, 31, 6, 0)),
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
      await tester.pumpAndSettle();

      // Press B -> selects display position 1 (`daily_option_1`), then Submit locks it.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
      await tester.pumpAndSettle();

      expect(tester.widget<PixelOptionTile>(find.byKey(const Key('daily_option_1'))).selected, isTrue);
      await tester.tap(find.byKey(const Key('daily_submit_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('daily_next_button')), findsOneWidget);
      expect(tester.widget<PixelOptionTile>(find.byKey(const Key('daily_option_1'))).selected, isTrue);

      // Pressing D while locked must not change selection.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
      await tester.pumpAndSettle();
      expect(tester.widget<PixelOptionTile>(find.byKey(const Key('daily_option_1'))).selected, isTrue);
      expect(tester.widget<PixelOptionTile>(find.byKey(const Key('daily_option_3'))).selected, isFalse);
    });

    testWidgets('Game Night Live Room responds to number key 2 by display position', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final liveRepo = LocalLiveRoomRepository(random: Random(5));
      final room = await liveRepo.createRoom(
        hostUserId: 'host-1',
        hostDisplayName: 'Ada',
        hostAvatarId: 'crown',
        title: 'Keyboard Party',
        sourceType: LiveSourceType.pack,
        questions: _soloBank().take(2).toList(),
      );
      await liveRepo.joinRoomByPin(
        userId: 'guest-2',
        pin: room.pin,
        displayName: 'Bob',
        avatarId: 'studentAvatar',
      );
      final activeRoom = await liveRepo.advanceRoom(
        roomId: room.id,
        userId: 'host-1',
        nextStatus: LiveRoomStatus.question,
      );

      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          liveRoomRepositoryProvider.overrideWithValue(liveRepo),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PixelTheme.light(),
            home: LiveRoomView(
              initialRoom: activeRoom,
              currentUserId: 'host-1',
              currentDisplayName: 'Ada',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Press digit 2 -> selects display position 1 (`live_option_1`) and locks answer.
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.pumpAndSettle();

      expect(find.textContaining('Answer locked in!'), findsOneWidget);
      expect(tester.widget<PixelOptionTile>(find.byKey(const Key('live_option_1'))).selected, isTrue);
    });

    testWidgets('PixelOptionTile exposes option semantics once without duplicating child texts',
        (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        var tapped = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: PixelTheme.light(),
            home: Scaffold(
              body: PixelOptionTile(
                key: const Key('sem_option_a'),
                letter: 'A',
                text: 'Paris',
                onTap: () => tapped = true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final node = tester.getSemantics(find.byKey(const Key('sem_option_a')));
        expect(node.label, 'Option A: Paris');
        expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
        expect(node.hasChildren, isFalse);

        await tester.tap(find.byKey(const Key('sem_option_a')));
        expect(tapped, isTrue);
      } finally {
        semanticsHandle.dispose();
      }
    });
  });

  group('PR B Fix 5: Shuffled options preserve original-index grading, review, and analytics', () {
    testWidgets('Classroom quiz EDU101 shuffles options, stays fixed across Previous/Next, grades 3/3, and Teacher Analytics shows 100%',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final authRepo = LocalAuthRepository();
      final quizRepo = LocalQuizRepository(authRepository: authRepo);
      final bundle = (await quizRepo.joinQuizByCode('EDU101'))!;

      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(FakeQuestionRepository()),
          attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
          authRepositoryProvider.overrideWithValue(authRepo),
          quizRepositoryProvider.overrideWithValue(quizRepo),
        ],
      );
      addTearDown(container.dispose);

      await container.read(authProvider.notifier).signIn(
            email: 'student@eduquest.demo',
            password: 'password123',
          );
      container.read(activeStudentQuizProvider.notifier).state = bundle;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PixelTheme.light(),
            home: const Scaffold(body: QuizView()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Begin Quiz'));
      await tester.pumpAndSettle();

      // Record Q1 display order, move to Q2 and back to Q1 -> order MUST NOT change!
      final q1OrderBefore = [
        for (var i = 0; i < 4; i++)
          tester.widget<PixelOptionTile>(find.byKey(Key('quiz_option_$i'))).text,
      ];
      await tester.tap(find.text('Next Question'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Previous'));
      await tester.pumpAndSettle();
      final q1OrderAfter = [
        for (var i = 0; i < 4; i++)
          tester.widget<PixelOptionTile>(find.byKey(Key('quiz_option_$i'))).text,
      ];
      expect(q1OrderAfter, q1OrderBefore);

      // Answer all 3 by text regardless of display order.
      for (final (idx, answerText) in const ['.py', 'def', 'Queue'].indexed) {
        await tester.tap(find.text(answerText));
        await tester.pumpAndSettle();
        await tester.tap(find.text(idx == 2 ? 'Finish Quiz' : 'Next Question'));
        await tester.pumpAndSettle();
      }

      expect(find.textContaining('You scored 3 / 3'), findsOneWidget);

      // Teacher Analytics still grades all 3 questions at 100% against original correctIndex.
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PixelTheme.light(),
            home: QuizAnalyticsView(quiz: bundle.quiz),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('100%'), findsWidgets);
    });

    testWidgets('Two players see the exact same Daily Quest option order for the same date',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Future<List<String>> readDisplayedOrder() async {
        final questionRepo = FakeQuestionRepository()..seedWith(_soloBank());
        final container = ProviderContainer(
          overrides: [
            isSupabaseConfiguredProvider.overrideWithValue(false),
            questionRepositoryProvider.overrideWithValue(questionRepo),
            dailyQuestNowProvider.overrideWithValue(() => DateTime.utc(2026, 12, 31, 6, 0)),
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
        await tester.pumpAndSettle();
        return [
          for (var i = 0; i < 4; i++)
            tester.widget<PixelOptionTile>(find.byKey(Key('daily_option_$i'))).text,
        ];
      }

      final player1Order = await readDisplayedOrder();
      final player2Order = await readDisplayedOrder();
      expect(player1Order, player2Order);
    });
  });
}
