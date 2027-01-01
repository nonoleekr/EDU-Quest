import 'package:eduquest/app/eduquest_app.dart';
import 'package:eduquest/data/repositories/auth_repository.dart';
import 'package:eduquest/data/repositories/quiz_repository.dart';
import 'package:eduquest/data/repositories/study_guide_repository.dart';
import 'package:eduquest/models/question.dart';
import 'package:eduquest/models/study_guide.dart';
import 'package:eduquest/providers/auth_provider.dart';
import 'package:eduquest/providers/preferences_provider.dart';
import 'package:eduquest/providers/quiz_providers.dart';
import 'package:eduquest/providers/repository_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_repositories.dart';

List<Question> _sampleBank() => [
      for (var i = 0; i < 6; i++)
        Question(
          id: 'sb-$i',
          category: 'Science',
          text: 'Sidebar test question $i?',
          options: const ['Right', 'Wrong 1', 'Wrong 2', 'Wrong 3'],
          correctIndex: 0,
          explanation: 'Explanation $i.',
        ),
    ];

ProviderContainer _makeContainer({
  LocalAuthRepository? authRepo,
  LocalQuizRepository? quizRepo,
  LocalStudyGuideRepository? studyGuideRepo,
  FakeQuestionRepository? questionRepo,
}) {
  final auth = authRepo ?? LocalAuthRepository();
  final quiz = quizRepo ?? LocalQuizRepository(authRepository: auth);
  final guides = studyGuideRepo ?? LocalStudyGuideRepository();
  final questions = questionRepo ?? (FakeQuestionRepository()..seedWith(_sampleBank()));

  return ProviderContainer(
    overrides: [
      isSupabaseConfiguredProvider.overrideWithValue(false),
      questionRepositoryProvider.overrideWithValue(questions),
      attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
      profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
      authRepositoryProvider.overrideWithValue(auth),
      quizRepositoryProvider.overrideWithValue(quiz),
      localStudyGuideRepositoryProvider.overrideWithValue(guides),
      studyGuideRepositoryProvider.overrideWithValue(guides),
    ],
  );
}

void main() {
  group('Part 2: Sidebar equal square tiles & AI Study Forge', () {
    testWidgets(
        'all sidebar tiles have identical square size (92x92) and are centred for students and teachers; student dashboard button removed, teacher button kept',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // 1) Student sidebar (5 tiles).
      final studentContainer = _makeContainer();
      addTearDown(studentContainer.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: studentContainer,
          child: const EduQuestApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Demo Student'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('pixel_navigation_rail')), findsOneWidget);
      // AI Study Forge button removed from student home dashboard.
      expect(find.byKey(const Key('student_ai_forge_button')), findsNothing);

      final railRect = tester.getRect(find.byKey(const Key('pixel_navigation_rail')));
      expect(railRect.width, 124);

      const studentTileKeys = [
        Key('nav_tile_home'),
        Key('nav_tile_quiz'),
        Key('nav_tile_forge'),
        Key('nav_tile_rankings'),
        Key('nav_tile_profile'),
      ];
      for (final key in studentTileKeys) {
        final rect = tester.getRect(find.byKey(key));
        expect(rect.width, 92, reason: '$key width should be 92');
        expect(rect.height, 92, reason: '$key height should be 92');
        // Centred inside the 124-wide rail (2px right border -> inner width 122, tolerance <= 2px).
        final leftGap = rect.left - railRect.left;
        final rightGap = railRect.right - rect.right;
        expect((leftGap - rightGap).abs(), lessThanOrEqualTo(2.0));
      }

      // 2) Short desktop window scrolls the sidebar without overflow.
      tester.view.physicalSize = const Size(1024, 340);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.drag(find.byKey(const Key('pixel_navigation_rail')), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 3) Teacher sidebar (4 tiles) + teacher AI Study Forge button preserved.
      tester.view.physicalSize = const Size(1280, 800);
      await studentContainer.read(authProvider.notifier).signOut();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Demo Teacher'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('teacher_ai_forge_button')), findsOneWidget);

      const teacherTileKeys = [
        Key('nav_tile_my_quizzes'),
        Key('nav_tile_forge'),
        Key('nav_tile_rankings'),
        Key('nav_tile_profile'),
      ];
      for (final key in teacherTileKeys) {
        final rect = tester.getRect(find.byKey(key));
        expect(rect.width, 92, reason: '$key width should be 92');
        expect(rect.height, 92, reason: '$key height should be 92');
      }
    });

    testWidgets(
        'Forge tile opens AI Study Forge without changing the active tab, returns to the same tab on Back, and refreshes teacher quizzes',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final authRepo = LocalAuthRepository();
      final quizRepo = LocalQuizRepository(authRepository: authRepo);
      final container = _makeContainer(authRepo: authRepo, quizRepo: quizRepo);
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const EduQuestApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Student: switch to Rankings tab, open Forge, go back -> still on Rankings.
      await tester.tap(find.text('Demo Student'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('nav_tile_rankings')));
      await tester.pumpAndSettle();
      expect(find.text('My Attempts'), findsOneWidget);

      await tester.tap(find.byKey(const Key('nav_tile_forge')));
      await tester.pumpAndSettle();
      expect(find.text('AI Study Forge'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('My Attempts'), findsOneWidget);

      // Teacher: switch to Rankings tab, open Forge, add a quiz in repo, go back -> still on Rankings and My Quizzes refreshes.
      await container.read(authProvider.notifier).signOut();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Demo Teacher'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('nav_tile_rankings')));
      await tester.pumpAndSettle();
      expect(find.text('Student Rankings (Global XP)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('nav_tile_forge')));
      await tester.pumpAndSettle();
      expect(find.text('AI Study Forge'), findsOneWidget);

      final teacher = container.read(authProvider).user!;
      await quizRepo.createQuiz(
        teacherId: teacher.id,
        teacherName: teacher.displayName,
        title: 'Freshly Forged Quiz',
        category: 'Science',
        description: 'Added during Forge visit',
        timeLimitSec: 300,
      );

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Student Rankings (Global XP)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('nav_tile_my_quizzes')));
      await tester.pumpAndSettle();
      expect(find.text('Freshly Forged Quiz'), findsOneWidget);
    });

    testWidgets(
        'during an active quiz: Stay keeps quiz running, Leave Quiz ends it, opens Forge, and going back lands on Home',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final container = _makeContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const EduQuestApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Demo Student'));
      await tester.pumpAndSettle();

      // Start solo quiz so Quiz tab is active and quizInProgressProvider is true.
      await tester.tap(find.text('Start Quiz'));
      await tester.pumpAndSettle();
      expect(container.read(quizInProgressProvider), isTrue);

      // Tap Forge -> "Leave Quiz?" dialog appears. Tap Stay -> quiz stays active!
      await tester.tap(find.byKey(const Key('nav_tile_forge')));
      await tester.pumpAndSettle();
      expect(find.text('Leave Quiz?'), findsOneWidget);

      await tester.tap(find.text('Stay'));
      await tester.pumpAndSettle();
      expect(container.read(quizInProgressProvider), isTrue);
      expect(find.text('Question 1 of 6'), findsOneWidget);

      // Tap Forge again -> tap Leave Quiz -> clears quiz, switches to Home, opens Forge.
      await tester.tap(find.byKey(const Key('nav_tile_forge')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Leave Quiz'));
      await tester.pumpAndSettle();

      expect(container.read(quizInProgressProvider), isFalse);
      expect(find.text('AI Study Forge'), findsOneWidget);

      // Going back from Forge returns to Home (not Quiz tab starting a new quiz).
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.textContaining('Welcome back'), findsOneWidget);
      expect(container.read(quizInProgressProvider), isFalse);
    });

    testWidgets('starting solo practice from AI Study Forge opened via sidebar opens the Quiz tab',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final authRepo = LocalAuthRepository();
      final guideRepo = LocalStudyGuideRepository();
      final container = _makeContainer(authRepo: authRepo, studyGuideRepo: guideRepo);
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const EduQuestApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Demo Student'));
      await tester.pumpAndSettle();

      final student = container.read(authProvider).user!;
      await guideRepo.saveGuide(
        StudyGuide(
          id: 'local-tome-1',
          ownerId: student.id,
          title: 'Sidebar Practice Deck',
          summaryMd: 'Quick review notes.',
          isLocalOnly: true,
          practiceQuestions: [
            Question(
              id: 'fp-1',
              category: 'Science',
              text: 'Forge practice Q1?',
              options: const ['Yes', 'No', 'Maybe', 'Never'],
              correctIndex: 0,
              explanation: 'Yes is right.',
            ),
            Question(
              id: 'fp-2',
              category: 'Science',
              text: 'Forge practice Q2?',
              options: const ['A', 'B', 'C', 'D'],
              correctIndex: 1,
              explanation: 'B is right.',
            ),
          ],
          createdAt: DateTime.utc(2026, 12, 31),
          updatedAt: DateTime.utc(2026, 12, 31),
        ),
      );

      await tester.tap(find.byKey(const Key('nav_tile_forge')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('forge_tab_tomes')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Practice (2 Qs)'));
      await tester.tap(find.text('Practice (2 Qs)'));
      await tester.pumpAndSettle();

      expect(find.text('Forge practice Q1?'), findsOneWidget);
      expect(container.read(quizInProgressProvider), isTrue);
    });

    testWidgets(
        'practice starts from the Forge after a finished solo quiz on the Quiz tab',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final singleQuestionRepo = FakeQuestionRepository()
        ..seedWith([
          Question(
            id: 'solo-finish-1',
            category: 'Science',
            text: 'Quick solo question?',
            options: const ['Right', 'Wrong 1', 'Wrong 2', 'Wrong 3'],
            correctIndex: 0,
            explanation: 'Right is correct.',
          ),
        ]);
      final guideRepo = LocalStudyGuideRepository();
      final container = _makeContainer(
        questionRepo: singleQuestionRepo,
        studyGuideRepo: guideRepo,
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const EduQuestApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Demo Student'));
      await tester.pumpAndSettle();

      final student = container.read(authProvider).user!;
      await guideRepo.saveGuide(
        StudyGuide(
          id: 'local-tome-after-results',
          ownerId: student.id,
          title: 'Post-Results Practice Deck',
          summaryMd: 'Notes.',
          isLocalOnly: true,
          practiceQuestions: [
            Question(
              id: 'pr-res-1',
              category: 'Science',
              text: 'Forge practice after results Q1?',
              options: const ['Alpha', 'Beta', 'Gamma', 'Delta'],
              correctIndex: 0,
              explanation: 'Alpha is right.',
            ),
          ],
          createdAt: DateTime.utc(2027, 1, 1),
          updatedAt: DateTime.utc(2027, 1, 1),
        ),
      );

      // Finish solo quiz and stay on its results page (still on Quiz tab = 1).
      await tester.tap(find.text('Start Quiz'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Right'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finish Quiz'));
      await tester.pumpAndSettle();
      expect(find.textContaining('You scored 1 / 1'), findsOneWidget);

      // Open Forge from sidebar and start practice while already on Quiz tab.
      await tester.tap(find.byKey(const Key('nav_tile_forge')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('forge_tab_tomes')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Practice (1 Qs)'));
      await tester.tap(find.text('Practice (1 Qs)'));
      await tester.pumpAndSettle();

      expect(find.text('Forge practice after results Q1?'), findsOneWidget);
      expect(find.textContaining('You scored 1 / 1'), findsNothing);
      expect(container.read(quizInProgressProvider), isTrue);
    });

    testWidgets(
        'practice starts from the Forge while a class quiz shows Begin Quiz',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final guideRepo = LocalStudyGuideRepository();
      final container = _makeContainer(studyGuideRepo: guideRepo);
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const EduQuestApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Demo Student'));
      await tester.pumpAndSettle();

      final student = container.read(authProvider).user!;
      await guideRepo.saveGuide(
        StudyGuide(
          id: 'local-tome-from-briefing',
          ownerId: student.id,
          title: 'From-Briefing Practice Deck',
          summaryMd: 'Notes.',
          isLocalOnly: true,
          practiceQuestions: [
            Question(
              id: 'pr-brief-1',
              category: 'Science',
              text: 'Forge practice from briefing Q1?',
              options: const ['One', 'Two', 'Three', 'Four'],
              correctIndex: 0,
              explanation: 'One is right.',
            ),
          ],
          createdAt: DateTime.utc(2027, 1, 1),
          updatedAt: DateTime.utc(2027, 1, 1),
        ),
      );

      // Join class quiz EDU101 and stop on its "Begin Quiz" briefing screen (Quiz tab = 1).
      await tester.enterText(find.byType(TextField).first, 'EDU101');
      await tester.tap(find.text('Join'));
      await tester.pumpAndSettle();
      expect(find.text('Begin Quiz'), findsOneWidget);

      // Open Forge from sidebar and start practice while Quiz tab shows Begin Quiz.
      await tester.tap(find.byKey(const Key('nav_tile_forge')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('forge_tab_tomes')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Practice (1 Qs)'));
      await tester.tap(find.text('Practice (1 Qs)'));
      await tester.pumpAndSettle();

      expect(find.text('Forge practice from briefing Q1?'), findsOneWidget);
      expect(find.text('Begin Quiz'), findsNothing);
      expect(container.read(quizInProgressProvider), isTrue);
    });

    testWidgets(
        'at 1440x1000 pixel_navigation_rail reaches the bottom of the window for students and teachers',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final authRepo = LocalAuthRepository();
      final quizRepo = LocalQuizRepository(authRepository: authRepo);
      final container = _makeContainer(authRepo: authRepo, quizRepo: quizRepo);
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const EduQuestApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Student at 1440x1000.
      await tester.tap(find.text('Demo Student'));
      await tester.pumpAndSettle();
      final studentRail = tester.getRect(find.byKey(const Key('pixel_navigation_rail')));
      expect(studentRail.bottom, 1000);

      // Teacher at 1440x1000 (including empty My Quizzes state).
      await container.read(authProvider.notifier).signOut();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Demo Teacher'));
      await tester.pumpAndSettle();

      final teacherRail = tester.getRect(find.byKey(const Key('pixel_navigation_rail')));
      expect(teacherRail.bottom, 1000);

      // Delete the demo quiz so My Quizzes is empty and verify rail still stretches to 1000.
      final teacher = container.read(authProvider).user!;
      final existing = await quizRepo.getTeacherQuizzes(teacher.id);
      for (final q in existing) {
        await quizRepo.deleteQuiz(q.id);
      }
      container.invalidate(teacherQuizzesProvider);
      await tester.pumpAndSettle();

      final emptyTeacherRail = tester.getRect(find.byKey(const Key('pixel_navigation_rail')));
      expect(emptyTeacherRail.bottom, 1000);
    });

    for (final themeMode in const [ThemeMode.light, ThemeMode.dark]) {
      testWidgets(
          'bottom bar fits at 360px wide without overflow for students (5 items) and teachers (4 items) in ${themeMode.name} mode',
          (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = _makeContainer();
        addTearDown(container.dispose);
        container.read(themeModeProvider.notifier).state = themeMode;

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const EduQuestApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Student bottom bar: 5 items (Home, Quiz, Forge, Rankings, Profile).
        await tester.tap(find.text('Demo Student'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('pixel_bottom_nav')), findsOneWidget);
        expect(find.byKey(const Key('pixel_navigation_rail')), findsNothing);
        expect(tester.takeException(), isNull);

        for (final label in const ['Home', 'Quiz', 'Forge', 'Rankings', 'Profile']) {
          final finder = find.descendant(
            of: find.byKey(const Key('pixel_bottom_nav')),
            matching: find.text(label),
          );
          expect(finder, findsOneWidget, reason: 'Student bottom bar missing $label');
          final rect = tester.getRect(finder);
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(360));
        }

        // Teacher bottom bar: 4 items (My Quizzes, Forge, Rankings, Profile).
        await container.read(authProvider.notifier).signOut();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Demo Teacher'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('pixel_bottom_nav')), findsOneWidget);
        expect(tester.takeException(), isNull);

        for (final label in const ['My Quizzes', 'Forge', 'Rankings', 'Profile']) {
          final finder = find.descendant(
            of: find.byKey(const Key('pixel_bottom_nav')),
            matching: find.text(label),
          );
          expect(finder, findsOneWidget, reason: 'Teacher bottom bar missing $label');
          final rect = tester.getRect(finder);
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(360));
        }
      });
    }
  });
}
