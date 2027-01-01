import 'package:eduquest/app/eduquest_app.dart';
import 'package:eduquest/data/local/demo_store.dart';
import 'package:eduquest/data/repositories/auth_repository.dart';
import 'package:eduquest/data/repositories/quiz_repository.dart';
import 'package:eduquest/models/quiz.dart';
import 'package:eduquest/models/question.dart';
import 'package:eduquest/providers/auth_provider.dart';
import 'package:eduquest/providers/preferences_provider.dart';
import 'package:eduquest/providers/quiz_providers.dart';
import 'package:eduquest/providers/repository_providers.dart';
import 'package:eduquest/theme/pixel_theme.dart';
import 'package:eduquest/widgets/pixel/pixel_sprites.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes/fake_repositories.dart';

List<Question> _testQuestions() {
  return [
    for (var i = 0; i < 6; i++)
      Question(
        id: 'sci-$i',
        category: 'Science',
        text: 'Science question $i?',
        options: const ['A', 'B', 'C', 'D'],
        correctIndex: 0,
        explanation: 'Because science.',
      ),
    for (var i = 0; i < 6; i++)
      Question(
        id: 'math-$i',
        category: 'Mathematics',
        text: 'Math question $i?',
        options: const ['A', 'B', 'C', 'D'],
        correctIndex: 1,
        explanation: 'Because math.',
      ),
  ];
}

/// Saves the first submission, then loses the reply on the way back.
class _LostReplyQuizRepository extends LocalQuizRepository {
  _LostReplyQuizRepository({super.authRepository});

  bool _lostOne = false;

  @override
  Future<QuizSubmissionResult> submitQuizAttempt({
    required String quizId,
    required String studentId,
    required String studentName,
    required List<int?> selectedIndexes,
    required String submissionId,
  }) async {
    final result = await super.submitQuizAttempt(
      quizId: quizId,
      studentId: studentId,
      studentName: studentName,
      selectedIndexes: selectedIndexes,
      submissionId: submissionId,
    );
    if (!_lostOne) {
      _lostOne = true;
      throw Exception('Connection lost');
    }
    return result;
  }
}

Future<ProviderContainer> _pumpApp(
  WidgetTester tester, {
  LocalQuizRepository Function(LocalAuthRepository auth)? quizRepository,
  DemoStore? store,
  Size viewport = const Size(1280, 800),
}) async {
  tester.view.physicalSize = viewport;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final questionRepo = FakeQuestionRepository()..seedWith(_testQuestions());
  final authRepo = LocalAuthRepository(store: store);
  final quizRepo =
      quizRepository?.call(authRepo) ?? LocalQuizRepository(authRepository: authRepo);

  final container = ProviderContainer(
    overrides: [
      isSupabaseConfiguredProvider.overrideWithValue(false),
      questionRepositoryProvider.overrideWithValue(questionRepo),
      attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
      profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
      demoStoreProvider.overrideWithValue(store),
      // With a store, the app builds its own repositories, as it does after a refresh.
      if (store == null) authRepositoryProvider.overrideWithValue(authRepo),
      if (store == null) quizRepositoryProvider.overrideWithValue(quizRepo),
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
  return container;
}

void main() {
  testWidgets('Auth validates empty Sign In and clears error when switching to Create Account',
      (WidgetTester tester) async {
    await _pumpApp(tester);

    await tester.tap(find.text('Sign In').last);
    await tester.pumpAndSettle();

    expect(find.text('Email and password are required.'), findsOneWidget);

    await tester.tap(find.text('Create Account'));
    await tester.pumpAndSettle();

    expect(find.text('Email and password are required.'), findsNothing);
    expect(find.text('Choose your role:'), findsOneWidget);
  });

  testWidgets('Student demo login shows dashboard with Join Quiz and solo categories',
      (WidgetTester tester) async {
    await _pumpApp(tester);

    expect(find.text('Demo Student'), findsOneWidget);
    await tester.tap(find.text('Demo Student'));
    await tester.pumpAndSettle();

    expect(find.text('EduQuest'), findsOneWidget);
    expect(find.text('Start Quiz'), findsOneWidget);
    expect(find.text('Join a Teacher Quiz'), findsOneWidget);
    expect(find.textContaining('Welcome back'), findsOneWidget);
    expect(find.text('Quiz by Category'), findsOneWidget);
  });

  testWidgets('Starting a solo quiz shows a real, timed question', (WidgetTester tester) async {
    await _pumpApp(tester);

    final guestButton = find.text('Continue Offline Practice');
    await tester.ensureVisible(guestButton);
    await tester.tap(guestButton);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Start Quiz'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Question 1 of 10'), findsOneWidget);
    expect(find.byKey(const Key('quiz_timer')), findsOneWidget);
  });

  testWidgets('Student can join Teacher quiz EDU101, see briefing, and complete it',
      (WidgetTester tester) async {
    await _pumpApp(tester);

    final studentBtn = find.text('Demo Student');
    await tester.ensureVisible(studentBtn);
    await tester.tap(studentBtn);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'EDU101');
    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();

    expect(find.text('Python & Computing Basics'), findsOneWidget);
    expect(find.text('Begin Quiz'), findsOneWidget);

    await tester.tap(find.text('Begin Quiz'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Question 1 of 3'), findsOneWidget);

    const answers = ['.py', 'def', 'Queue'];
    for (var i = 0; i < answers.length; i++) {
      await tester.tap(find.text(answers[i]));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final btnLabel = i == answers.length - 1 ? 'Finish Quiz' : 'Next Question';
      await tester.tap(find.text(btnLabel));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    expect(find.textContaining('You scored 3 / 3'), findsOneWidget);
    expect(find.text('Answer Review'), findsOneWidget);
    expect(find.text('Back to Home'), findsOneWidget);
    expect(find.text('+60 XP Earned'), findsOneWidget);
    expect(find.text('Your answer: .py'), findsOneWidget);

    // A second run is practice, and the results say so.
    await tester.ensureVisible(find.text('Practice Again'));
    await tester.tap(find.text('Practice Again'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Begin Quiz'));
    await tester.pump();
    for (final label in ['Next Question', 'Next Question', 'Finish Quiz', 'Submit anyway']) {
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.textContaining('XP Earned'), findsNothing);
    expect(find.text('Keep Practicing'), findsOneWidget);
    expect(find.text('Your answer: Skipped'), findsNWidgets(3));
    expect(find.textContaining('Practice run'), findsOneWidget);
  });

  testWidgets('The join code box takes 6 letters or numbers and clears its error',
      (WidgetTester tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('Demo Student'));
    await tester.pumpAndSettle();
    final box = find.byType(TextField).first;
    await tester.enterText(box, ' zz-z 999DU101');
    expect(find.text('zzz999'), findsOneWidget);
    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No published quiz found'), findsOneWidget);
    await tester.enterText(box, 'EDU');
    await tester.pump();
    expect(find.textContaining('No published quiz found'), findsNothing);
  });

  testWidgets('Quiz form errors sit beside the field and clear when it is fixed',
      (WidgetTester tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('Demo Teacher'));
    await tester.pumpAndSettle();
    expect(find.text('3 Questions'), findsOneWidget);
    expect(find.text('2:00'), findsOneWidget);
    await tester.tap(find.text('New Quiz'));
    await tester.pumpAndSettle();
    final title = find.widgetWithText(TextField, 'Quiz Title');
    final time = find.widgetWithText(TextField, 'Time Limit (seconds)');
    await tester.enterText(time, 'soon');
    await tester.ensureVisible(find.text('Save & Add Questions'));
    await tester.tap(find.text('Save & Add Questions'));
    await tester.pumpAndSettle();
    expect(find.text('Quiz title is required.'), findsOneWidget);
    expect(find.text('Enter the seconds as a number above 0.'), findsOneWidget);
    await tester.enterText(title, 'My first quiz');
    await tester.enterText(time, '90');
    await tester.pumpAndSettle();
    expect(find.text('Quiz title is required.'), findsNothing);
    expect(find.text('Enter the seconds as a number above 0.'), findsNothing);
  });

  testWidgets('On a phone the demo buttons stack and the student top bar has room for the name',
      (WidgetTester tester) async {
    await _pumpApp(tester, viewport: const Size(375, 812));
    final teacher = tester.getRect(find.text('Demo Teacher'));
    final student = tester.getRect(find.text('Demo Student'));
    expect(student.top, greaterThan(teacher.bottom));
    await tester.ensureVisible(find.text('Demo Student'));
    await tester.tap(find.text('Demo Student'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Sign Out'), findsNothing);
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Sign Out / Switch Role'), findsOneWidget);
  });

  testWidgets('A refused submission explains why and lets the student retry or leave',
      (WidgetTester tester) async {
    final container = await _pumpApp(tester);
    final studentBtn = find.text('Demo Student');
    await tester.ensureVisible(studentBtn);
    await tester.tap(studentBtn);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'EDU101');
    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Begin Quiz'));
    await tester.pump();

    // The teacher's due date passes while the student is answering.
    final repo = container.read(quizRepositoryProvider);
    final quiz = (await repo.getTeacherQuizzes('teacher-demo-1')).single;
    await repo.updateQuiz(quiz.copyWith(dueAt: DateTime(2020)));
    for (final label in ['Next Question', 'Next Question', 'Finish Quiz', 'Submit anyway']) {
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    expect(find.textContaining('closed on its due date'), findsOneWidget);
    expect(find.text('Send Again'), findsOneWidget);
    await tester.tap(find.text('Back to Home'));
    await tester.pumpAndSettle();
    expect(find.text('Join'), findsOneWidget);
  });

  testWidgets('Send Again after a lost reply shows the graded result, not a practice one',
      (WidgetTester tester) async {
    final container = await _pumpApp(
      tester,
      quizRepository: (auth) => _LostReplyQuizRepository(authRepository: auth),
    );
    final studentBtn = find.text('Demo Student');
    await tester.ensureVisible(studentBtn);
    await tester.tap(studentBtn);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'EDU101');
    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Begin Quiz'));
    await tester.pump();
    for (final label in ['Next Question', 'Next Question', 'Finish Quiz', 'Submit anyway', 'Send Again']) {
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    expect(find.text('Send Again'), findsNothing);
    final student = container.read(authProvider).user!;
    final attempts =
        await container.read(quizRepositoryProvider).getAttemptsForStudent(student.id);
    expect(attempts, hasLength(1));
    expect(find.textContaining('Practice run'), findsNothing);
  });

  testWidgets('Teacher demo login shows My Quizzes, Teacher Profile, and New Quiz editor',
      (WidgetTester tester) async {
    await _pumpApp(tester);

    await tester.tap(find.text('Demo Teacher'));
    await tester.pumpAndSettle();

    expect(find.text('EduQuest · Teacher'), findsOneWidget);
    expect(find.text('Python & Computing Basics'), findsOneWidget);
    expect(find.textContaining('EDU101'), findsOneWidget);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('EduQuest Teacher'), findsOneWidget);
    expect(find.text('Reset My Stats'), findsNothing);
    expect(find.text('Achievement Crests'), findsNothing);

    await tester.tap(find.text('My Quizzes'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('New Quiz'));
    await tester.pumpAndSettle();

    expect(find.text('Create Quiz'), findsWidgets);
    expect(find.text('Save & Add Questions'), findsOneWidget);
  });

  testWidgets('A refresh keeps the demo teacher signed in until the demo is reset',
      (WidgetTester tester) async {
    final store = FakeDemoStore();
    await _pumpApp(tester, store: store);
    await tester.tap(find.text('Demo Teacher'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    final container = await _pumpApp(tester, store: store);
    expect(find.text('EduQuest · Teacher'), findsOneWidget);
    expect(find.text('Demo Teacher'), findsNothing);

    await container.read(quizRepositoryProvider).deleteQuiz('quiz-sample-101');
    await container.read(authProvider.notifier).signOut();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Reset demo data'));
    await tester.tap(find.text('Reset demo data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(store.values, isEmpty);
    expect(await container.read(quizRepositoryProvider).joinQuizByCode('EDU101'), isNotNull);
  });

  for (final viewport in const [Size(1280, 800), Size(375, 812)]) {
    testWidgets('A draft quiz leads the teacher to publish it at ${viewport.width.toInt()} px',
        (WidgetTester tester) async {
      final container = await _pumpApp(tester, viewport: viewport);
      await container
          .read(authProvider.notifier)
          .signIn(email: 'teacher@eduquest.demo', password: 'password123');
      final repo = container.read(quizRepositoryProvider);
      final quiz = await repo.createQuiz(
        teacherId: 'teacher-demo-1',
        teacherName: 'Ms. Ada Lovelace',
        title: 'My first quiz',
        description: '',
        category: 'Science',
        timeLimitSec: 120,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining(quiz.joinCode), findsNothing);
      expect(find.textContaining('Add a question, then publish'), findsOneWidget);
      expect(find.text('Publish'), findsNothing);

      await tester.tap(find.text('Questions').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('This quiz is a draft'), findsOneWidget);
      expect(find.text('Publish Quiz'), findsNothing);

      await repo.saveQuizQuestion(quiz.id, _testQuestions().first.copyWith(id: ''));
      container.invalidate(quizQuestionsProvider(quiz.id));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Publish Quiz'));
      await tester.pumpAndSettle();
      expect(find.textContaining('This quiz is a draft'), findsNothing);
      expect(find.textContaining('join with code ${quiz.joinCode}'), findsOneWidget);
      expect(await repo.joinQuizByCode(quiz.joinCode), isNotNull);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Code: ${quiz.joinCode}'), findsOneWidget);
    });
  }

  testWidgets('A draft with questions can be published from its card', (WidgetTester tester) async {
    final container = await _pumpApp(tester);
    final repo = container.read(quizRepositoryProvider);
    final sample = (await repo.getTeacherQuizzes('teacher-demo-1')).single;
    await repo.updateQuiz(sample.copyWith(isPublished: false));
    await tester.tap(find.text('Demo Teacher'));
    await tester.pumpAndSettle();
    expect(find.textContaining('EDU101'), findsNothing);
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();
    expect(find.text('Code: EDU101'), findsOneWidget);
    expect(find.text('Publish'), findsNothing);
  });

  testWidgets('Theme defaults to Daylight Scroll light mode and toggles to Dungeon Night',
      (WidgetTester tester) async {
    final container = await _pumpApp(tester);

    expect(container.read(themeModeProvider), ThemeMode.light);
    final scaffoldCtx = tester.element(find.byType(Scaffold).first);
    expect(scaffoldCtx.pixel.canvas, PixelThemeTokens.daylight.canvas);
    final lightIcon = tester.widget<PixelSpriteIcon>(
      find.descendant(
        of: find.byKey(const Key('theme_toggle_button')),
        matching: find.byType(PixelSpriteIcon),
      ),
    );
    expect(lightIcon.sprite, PixelSprite.sun);

    await tester.tap(find.byKey(const Key('theme_toggle_button')));
    await tester.pumpAndSettle();

    expect(container.read(themeModeProvider), ThemeMode.dark);
    final darkCtx = tester.element(find.byType(Scaffold).first);
    expect(darkCtx.pixel.canvas, PixelThemeTokens.dungeon.canvas);
    final darkIcon = tester.widget<PixelSpriteIcon>(
      find.descendant(
        of: find.byKey(const Key('theme_toggle_button')),
        matching: find.byType(PixelSpriteIcon),
      ),
    );
    expect(darkIcon.sprite, PixelSprite.moon);
  });

  testWidgets('SFX defaults to enabled and toggles via AppBar speaker button',
      (WidgetTester tester) async {
    final container = await _pumpApp(tester);

    expect(container.read(sfxEnabledProvider), isTrue);
    await tester.tap(find.byKey(const Key('sfx_toggle_button')));
    await tester.pumpAndSettle();
    expect(container.read(sfxEnabledProvider), isFalse);
  });

  testWidgets('Responsive shell uses PixelBottomNav on 390x844 and NavigationRail on 1280x800',
      (WidgetTester tester) async {
    await _pumpApp(tester, viewport: const Size(390, 844));
    await tester.tap(find.text('Demo Student'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pixel_bottom_nav')), findsOneWidget);
    expect(find.byKey(const Key('pixel_navigation_rail')), findsNothing);
    expect(find.text('Start Quiz'), findsOneWidget);
    expect(find.text('Join'), findsOneWidget);

    await _pumpApp(tester, viewport: const Size(1280, 800));
    await tester.tap(find.text('Demo Student'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pixel_navigation_rail')), findsOneWidget);
    expect(find.byKey(const Key('pixel_bottom_nav')), findsNothing);
  });

  testWidgets('Tapping Science (6 questions) launches strictly 6 Science questions',
      (WidgetTester tester) async {
    await _pumpApp(tester);

    await tester.tap(find.text('Demo Student'));
    await tester.pumpAndSettle();

    final scienceCard = find.text('Science');
    await tester.ensureVisible(scienceCard);
    await tester.tap(scienceCard);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Question 1 of 6'), findsOneWidget);
    expect(find.textContaining('Science question'), findsOneWidget);
    expect(find.byKey(const Key('quiz_timer')), findsOneWidget);
  });
}
