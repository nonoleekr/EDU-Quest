import 'package:eduquest/data/repositories/auth_repository.dart';
import 'package:eduquest/data/repositories/quiz_repository.dart';
import 'package:eduquest/data/repositories/study_guide_repository.dart';
import 'package:eduquest/models/question.dart';
import 'package:eduquest/models/quiz.dart';
import 'package:eduquest/providers/auth_provider.dart';
import 'package:eduquest/providers/quiz_providers.dart';
import 'package:eduquest/providers/repository_providers.dart';
import 'package:eduquest/theme/pixel_theme.dart';
import 'package:eduquest/views/ai/ai_study_forge_view.dart';
import 'package:eduquest/views/quiz_view.dart';
import 'package:eduquest/views/teacher/question_manager_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_repositories.dart';

class _CountingQuizRepository extends LocalQuizRepository {
  _CountingQuizRepository({super.authRepository});

  int submitCalls = 0;

  @override
  Future<QuizSubmissionResult> submitQuizAttempt({
    required String quizId,
    required String studentId,
    required String studentName,
    required List<int?> selectedIndexes,
    required String submissionId,
  }) async {
    submitCalls += 1;
    return super.submitQuizAttempt(
      quizId: quizId,
      studentId: studentId,
      studentName: studentName,
      selectedIndexes: selectedIndexes,
      submissionId: submissionId,
    );
  }
}

void main() {
  group('PR A Fix 1: Add Question has no preset correct answer', () {
    for (final viewport in const [Size(1280, 800), Size(375, 812)]) {
      testWidgets(
          'new question starts unselected, rejects save without choice while keeping text, and editing keeps C selected (${viewport.width.toInt()}px)',
          (tester) async {
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final authRepo = LocalAuthRepository();
        final quizRepo = LocalQuizRepository(authRepository: authRepo);
        final quiz = await quizRepo.createQuiz(
          teacherId: 'teacher-demo-1',
          teacherName: 'Ms. Ada Lovelace',
          title: 'Fractions Quiz',
          description: '',
          category: 'Mathematics',
          timeLimitSec: 120,
        );
        await quizRepo.saveQuizQuestion(
          quiz.id,
          Question(
            id: '',
            quizId: quiz.id,
            category: 'Mathematics',
            text: 'What is 1/2 + 1/4?',
            options: const ['2/6', '1/3', '3/4', '1'],
            correctIndex: 2, // C
            explanation: '2/4 + 1/4 = 3/4',
          ),
        );

        final container = ProviderContainer(
          overrides: [
            isSupabaseConfiguredProvider.overrideWithValue(false),
            authRepositoryProvider.overrideWithValue(authRepo),
            quizRepositoryProvider.overrideWithValue(quizRepo),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PixelTheme.light(),
              home: QuestionManagerView(quiz: quiz),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Open Add Question -> no radio selected.
        await tester.tap(find.text('Add Question'));
        await tester.pumpAndSettle();

        final radioGroup = tester.widget<RadioGroup<int>>(find.byType(RadioGroup<int>));
        expect(radioGroup.groupValue, isNull);

        await tester.enterText(
          find.widgetWithText(TextField, 'Question Prompt'),
          'What is 2 + 2?',
        );
        await tester.enterText(find.widgetWithText(TextField, 'Option A'), '3');
        await tester.enterText(find.widgetWithText(TextField, 'Option B'), '4');
        await tester.enterText(find.widgetWithText(TextField, 'Option C'), '5');
        await tester.enterText(find.widgetWithText(TextField, 'Option D'), '6');

        await tester.ensureVisible(find.text('Save'));
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        // Error appears beside options, typed text is preserved, nothing saved.
        expect(find.byKey(const Key('question_answer_error')), findsOneWidget);
        expect(find.text('Please select a valid correct answer.'), findsOneWidget);
        expect(find.text('What is 2 + 2?'), findsOneWidget);
        expect((await quizRepo.getQuizQuestions(quiz.id)).length, 1);

        // Close dialog/sheet.
        await tester.ensureVisible(find.text('Cancel'));
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // 2. Edit existing question whose answer is C -> opens with index 2 selected.
        await tester.tap(find.byIcon(Icons.edit_outlined).first);
        await tester.pumpAndSettle();

        final editRadioGroup = tester.widget<RadioGroup<int>>(find.byType(RadioGroup<int>));
        expect(editRadioGroup.groupValue, 2);
      });
    }
  });

  group('PR A Fix 2: NotebookLM import rejects unstructured prose and reports dropped questions',
      () {
    testWidgets(
        'rejects unstructured prose while keeping input, labels notes-only pack cleanly, and reports dropped invalid question',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final authRepo = LocalAuthRepository();
      final guideRepo = LocalStudyGuideRepository();
      final quizRepo = LocalQuizRepository(
        authRepository: authRepo,
        studyGuideRepository: guideRepo,
      );

      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          authRepositoryProvider.overrideWithValue(authRepo),
          quizRepositoryProvider.overrideWithValue(quizRepo),
          localStudyGuideRepositoryProvider.overrideWithValue(guideRepo),
          studyGuideRepositoryProvider.overrideWithValue(guideRepo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authProvider.notifier).signIn(
            email: 'teacher@eduquest.demo',
            password: 'password123',
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PixelTheme.light(),
            home: const AiStudyForgeView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('forge_tab_notebooklm')));
      await tester.pumpAndSettle();

      // 1. Unstructured prose gives error, keeps text in box, shows no save button.
      const prose = '1/2 + 1/4 = 3/4 because 1/2 is 2/4.';
      await tester.enterText(find.byKey(const Key('nlm_paste_field')), prose);
      await tester.ensureVisible(find.byKey(const Key('nlm_parse_button')));
      await tester.tap(find.byKey(const Key('nlm_parse_button')));
      await tester.pumpAndSettle();

      expect(find.textContaining('No questions found.'), findsOneWidget);
      expect(find.text(prose), findsOneWidget);
      expect(find.byKey(const Key('draft_save_teacher_button')), findsNothing);

      // 2. Notes-only pack with headings uses "Save study notes only" (never "Save 0 Qs").
      const notesOnly = '''
# Fractions Review

## Summary
Find a common denominator before adding fractions.

## Study Notes
- **Equivalent Fractions:** 1/2 equals 2/4.
''';
      await tester.enterText(find.byKey(const Key('nlm_paste_field')), notesOnly);
      await tester.ensureVisible(find.byKey(const Key('nlm_parse_button')));
      await tester.tap(find.byKey(const Key('nlm_parse_button')));
      await tester.pumpAndSettle();

      expect(find.text('Save study notes only'), findsOneWidget);
      expect(find.textContaining('Save 0 Qs'), findsNothing);

      // Return to input and paste 4 valid + 1 invalid question.
      await tester.tap(find.text('Back to Input'));
      await tester.pumpAndSettle();

      const fourValidOneBad = '''
```json
{
  "title": "Math Pack",
  "summary": "Basic arithmetic practice.",
  "notes": [],
  "questions": [
    {"text": "1+1?", "options": ["1","2","3","4"], "correctIndex": 1},
    {"text": "2+2?", "options": ["2","3","4","5"], "correctIndex": 2},
    {"text": "3+3?", "options": ["4","5","6","7"], "correctIndex": 2},
    {"text": "4+4?", "options": ["6","7","8","9"], "correctIndex": 2},
    {"text": "Broken question?", "options": ["Only one"], "correctIndex": 0}
  ]
}
```
''';
      await tester.enterText(find.byKey(const Key('nlm_paste_field')), fourValidOneBad);
      await tester.ensureVisible(find.byKey(const Key('nlm_parse_button')));
      await tester.tap(find.byKey(const Key('nlm_parse_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('draft_warnings_panel')), findsOneWidget);
      expect(find.textContaining('1 question was dropped'), findsOneWidget);
      expect(find.textContaining('Question 5'), findsOneWidget);
      expect(find.text('Save 4 Qs & Study Tome'), findsOneWidget);
    });
  });

  group('PR A Fix 3: Warn before submitting blank answers on assigned quiz', () {
    Future<({ProviderContainer container, _CountingQuizRepository quizRepo})> pumpAssignedQuiz(
      WidgetTester tester, {
      int timeLimitSec = 120,
    }) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final authRepo = LocalAuthRepository();
      final quizRepo = _CountingQuizRepository(authRepository: authRepo);
      final baseBundle = (await quizRepo.joinQuizByCode('EDU101'))!;
      final bundle = StudentQuizBundle(
        quiz: baseBundle.quiz.copyWith(timeLimitSec: timeLimitSec),
        questions: baseBundle.questions,
      );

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

      return (container: container, quizRepo: quizRepo);
    }

    testWidgets('shows warning with blank count and Go to question N jumps to first blank; complete quiz submits with no dialog',
        (tester) async {
      final env = await pumpAssignedQuiz(tester);

      // Leave Q1 blank -> Next -> Answer Q2 -> Next -> Leave Q3 blank -> Finish Quiz.
      await tester.tap(find.text('Next Question'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('def'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next Question'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Finish Quiz'));
      await tester.pumpAndSettle();

      expect(find.textContaining('2 questions are unanswered.'), findsOneWidget);
      expect(find.text('Go to question 1'), findsOneWidget);
      expect(env.quizRepo.submitCalls, 0);

      // Jump to question 1, answer it, go to Q3, answer it -> complete quiz submits directly.
      await tester.tap(find.byKey(const Key('blank_goto_button')));
      await tester.pumpAndSettle();
      expect(find.text('Question 1 of 3'), findsOneWidget);

      await tester.tap(find.text('.py'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next Question'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next Question'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Queue'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Finish Quiz'));
      await tester.pumpAndSettle();

      // No warning dialog appeared and quiz submitted cleanly once.
      expect(find.text('Submit with Blank Answers?'), findsNothing);
      expect(env.quizRepo.submitCalls, 1);
      expect(find.text('Answer Review'), findsOneWidget);
    });

    testWidgets('time running out while blank warning dialog is open closes dialog and submits exactly once',
        (tester) async {
      final env = await pumpAssignedQuiz(tester, timeLimitSec: 3);

      // Advance to Q3 leaving all 3 blank and open the blank-answer warning dialog.
      await tester.tap(find.text('Next Question'));
      await tester.pump();
      await tester.tap(find.text('Next Question'));
      await tester.pump();
      await tester.tap(find.text('Finish Quiz'));
      await tester.pumpAndSettle();

      expect(find.textContaining('3 questions are unanswered.'), findsOneWidget);
      expect(env.quizRepo.submitCalls, 0);

      // Let the 3-second timer expire while dialog is open.
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      expect(find.text('Submit with Blank Answers?'), findsNothing);
      expect(env.quizRepo.submitCalls, 1);
      expect(find.text('Answer Review'), findsOneWidget);
    });
  });
}
