import 'package:eduquest/app/eduquest_app.dart';
import 'package:eduquest/app/router.dart';
import 'package:eduquest/data/repositories/auth_repository.dart';
import 'package:eduquest/data/repositories/quiz_repository.dart';
import 'package:eduquest/models/question.dart';
import 'package:eduquest/providers/auth_provider.dart';
import 'package:eduquest/providers/quiz_providers.dart';
import 'package:eduquest/providers/repository_providers.dart';
import 'package:eduquest/services/pending_join_storage.dart';
import 'package:eduquest/theme/pixel_theme.dart';
import 'package:eduquest/utils/invite_link.dart';
import 'package:eduquest/views/auth/auth_view.dart';
import 'package:eduquest/views/teacher/teacher_quizzes_view.dart';
import 'package:eduquest/widgets/navigation_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_repositories.dart';

List<Question> _multiCategoryBank() => [
      Question(
        id: 'sci-1',
        category: 'Science',
        text: 'What is the chemical symbol for Water?',
        options: ['H2O', 'CO2', 'NaCl', 'O2'],
        correctIndex: 0,
        explanation: 'Water is H2O.',
      ),
      Question(
        id: 'sci-2',
        category: 'Science',
        text: 'Which planet is known as the Red Planet?',
        options: ['Venus', 'Mars', 'Jupiter', 'Saturn'],
        correctIndex: 1,
        explanation: 'Mars is the Red Planet.',
      ),
      Question(
        id: 'math-1',
        category: 'Mathematics',
        text: 'What is 7 * 8?',
        options: ['54', '56', '64', '48'],
        correctIndex: 1,
        explanation: '7 * 8 = 56.',
      ),
      Question(
        id: 'tech-1',
        category: 'Technology',
        text: 'What does HTTP stand for?',
        options: [
          'HyperText Transfer Protocol',
          'High Tech Transmission Path',
          'Host Terminal Transport Port',
          'Hybrid Text Tooling Protocol',
        ],
        correctIndex: 0,
        explanation: 'HTTP is HyperText Transfer Protocol.',
      ),
    ];

class _RecordingGoogleAuthRepo extends LocalAuthRepository {
  int googleSignInCalls = 0;
  Exception? nextGoogleError;

  @override
  Future<void> signInWithGoogle() async {
    googleSignInCalls++;
    if (nextGoogleError != null) {
      final err = nextGoogleError!;
      nextGoogleError = null;
      throw err;
    }
  }
}

void main() {
  tearDown(() {
    PendingJoinStorage.write(null);
  });

  group('Invite link helper', () {
    test('normalizes join codes and builds web invite URLs', () {
      expect(normalizeJoinCode('  edu-101! '), 'EDU101');
      expect(normalizeJoinCode('abcdef999'), 'ABCDEF');

      final prod = buildQuizInviteLink(
        'edu101',
        baseUri: Uri.parse('https://eduquest-quiz-2026.web.app/#/teacher'),
      );
      expect(prod, 'https://eduquest-quiz-2026.web.app/#/join/EDU101');

      final local = buildQuizInviteLink(
        'abc123',
        baseUri: Uri.parse('http://127.0.0.1:8080/#/teacher'),
      );
      expect(local, 'http://127.0.0.1:8080/#/join/ABC123');

      final fallback = buildQuizInviteLink(
        'xyz789',
        baseUri: Uri.parse('file:///tmp/test'),
      );
      expect(fallback, 'https://eduquest-quiz-2026.web.app/#/join/XYZ789');
    });
  });

  group('Quiz tab Category Picker', () {
    testWidgets('tapping Quiz in sidebar opens category picker without starting timer',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final authRepo = LocalAuthRepository();
      final quizRepo = LocalQuizRepository(authRepository: authRepo);
      final questionRepo = FakeQuestionRepository()..seedWith(_multiCategoryBank());

      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(questionRepo),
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

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PixelTheme.light(),
            home: const MainNavigationShell(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tapping Quiz in the sidebar must show the Category Picker, NOT a running quiz.
      await tester.tap(find.byKey(const Key('nav_tile_quiz')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('quiz_category_picker')), findsOneWidget);
      expect(find.text('Choose Your Quiz'), findsOneWidget);
      expect(find.byKey(const Key('quiz_picker_mixed_button')), findsOneWidget);
      expect(find.byKey(const Key('quiz_picker_category_Science')), findsOneWidget);
      expect(find.byKey(const Key('quiz_picker_category_Mathematics')), findsOneWidget);
      expect(container.read(quizInProgressProvider), isFalse);

      // Switching away from the picker does NOT show "Leave Quiz?".
      await tester.tap(find.byKey(const Key('nav_tile_rankings')));
      await tester.pumpAndSettle();
      expect(find.text('Leave Quiz?'), findsNothing);

      // Go back to Quiz picker and pick Science.
      await tester.tap(find.byKey(const Key('nav_tile_quiz')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('quiz_picker_category_Science')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Solo Practice · Science'), findsOneWidget);
      expect(find.text('Question 1 of 2'), findsOneWidget);
      expect(container.read(quizInProgressProvider), isTrue);

      // Finish the 2-question Science quiz and verify Choose Category returns to picker.
      await tester.tap(find.byKey(const Key('quiz_option_0')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next Question'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('quiz_option_0')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finish Quiz'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('results_choose_category_button')), findsOneWidget);
      await tester.tap(find.byKey(const Key('results_choose_category_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('quiz_category_picker')), findsOneWidget);
    });

    testWidgets('entering a teacher join code inside Quiz picker opens briefing',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final authRepo = LocalAuthRepository();
      final quizRepo = LocalQuizRepository(authRepository: authRepo);
      final questionRepo = FakeQuestionRepository()..seedWith(_multiCategoryBank());

      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(questionRepo),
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

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PixelTheme.light(),
            home: const MainNavigationShell(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('nav_tile_quiz')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('quiz_picker_join_code_field')), 'EDU101');
      await tester.tap(find.byKey(const Key('quiz_picker_join_button')));
      await tester.pumpAndSettle();

      expect(find.text('Begin Quiz'), findsOneWidget);
    });
  });

  group('Direct /join/:code invite links & Teacher Copy Link', () {
    testWidgets('signed-in student opening /join/EDU101 lands on Pre-Quiz Briefing',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final authRepo = LocalAuthRepository();
      final quizRepo = LocalQuizRepository(authRepository: authRepo);
      final questionRepo = FakeQuestionRepository()..seedWith(_multiCategoryBank());

      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(questionRepo),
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

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const EduQuestApp(),
        ),
      );
      await tester.pumpAndSettle();

      container.read(routerProvider).go('/join/edu101');
      await tester.pumpAndSettle();

      expect(find.text('Begin Quiz'), findsOneWidget);
      expect(find.textContaining('Python & Computing Basics'), findsOneWidget);
    });

    testWidgets('signed-out visitor opening /join/EDU101 sees invite banner then auto-joins after sign-in',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final authRepo = LocalAuthRepository();
      final quizRepo = LocalQuizRepository(authRepository: authRepo);
      final questionRepo = FakeQuestionRepository()..seedWith(_multiCategoryBank());

      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(questionRepo),
          attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
          authRepositoryProvider.overrideWithValue(authRepo),
          quizRepositoryProvider.overrideWithValue(quizRepo),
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

      container.read(routerProvider).go('/join/EDU101');
      await tester.pumpAndSettle();

      // Redirected to /auth with invite banner visible.
      expect(find.byKey(const Key('auth_pending_join_banner')), findsOneWidget);
      expect(find.textContaining('Invited to Quiz EDU101'), findsOneWidget);

      // Sign in as Demo Student -> should automatically resolve EDU101 and land on Briefing!
      await tester.tap(find.text('Demo Student'));
      await tester.pumpAndSettle();

      expect(find.text('Begin Quiz'), findsOneWidget);
    });

    testWidgets('signed-in student opening unknown /join/NOPE99 shows error and retry input',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final authRepo = LocalAuthRepository();
      final quizRepo = LocalQuizRepository(authRepository: authRepo);
      final questionRepo = FakeQuestionRepository()..seedWith(_multiCategoryBank());

      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(questionRepo),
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

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const EduQuestApp(),
        ),
      );
      await tester.pumpAndSettle();

      container.read(routerProvider).go('/join/NOPE99');
      await tester.pumpAndSettle();

      expect(find.textContaining('No published quiz found for code "NOPE99"'), findsOneWidget);
      expect(find.byKey(const Key('join_route_code_field')), findsOneWidget);
    });

    testWidgets('signed-in teacher opening /join/EDU101 sees teacher account notice',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final authRepo = LocalAuthRepository();
      final quizRepo = LocalQuizRepository(authRepository: authRepo);
      final questionRepo = FakeQuestionRepository()..seedWith(_multiCategoryBank());

      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(questionRepo),
          attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
          authRepositoryProvider.overrideWithValue(authRepo),
          quizRepositoryProvider.overrideWithValue(quizRepo),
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
          child: const EduQuestApp(),
        ),
      );
      await tester.pumpAndSettle();

      container.read(routerProvider).go('/join/EDU101');
      await tester.pumpAndSettle();

      expect(find.text('Teacher Account Active'), findsOneWidget);
      expect(find.text('Back to My Quizzes'), findsOneWidget);
    });

    testWidgets('TeacherQuizzesView Copy Link button copies /#/join/:code for published quizzes only',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String? copiedText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText = (call.arguments as Map)['text'] as String?;
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final authRepo = LocalAuthRepository();
      final quizRepo = LocalQuizRepository(authRepository: authRepo);
      final teacher = await authRepo.signIn(
        email: 'teacher@eduquest.demo',
        password: 'password123',
      );
      final draft = await quizRepo.createQuiz(
        teacherId: teacher.id,
        teacherName: teacher.displayName,
        title: 'Unpublished Draft Quiz',
        description: '',
        category: 'Science',
        timeLimitSec: 120,
        isPublished: false,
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

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PixelTheme.light(),
            home: const TeacherQuizzesView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Draft quiz must NOT expose Copy Link; published EDU101 quiz MUST.
      expect(find.byKey(Key('copy_invite_link_${draft.id}')), findsNothing);
      final copyBtn = find.text('Copy Link');
      expect(copyBtn, findsOneWidget);

      await tester.tap(copyBtn);
      await tester.pumpAndSettle();

      expect(copiedText, isNotNull);
      expect(copiedText, endsWith('/#/join/EDU101'));
      expect(find.textContaining('Invite link copied! (EDU101)'), findsOneWidget);
    });
  });

  group('Google Sign-In / Sign-Up UI', () {
    testWidgets('shows Continue/Sign Up with Google in Cloud Mode and invokes repository',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final authRepo = _RecordingGoogleAuthRepo();
      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(true),
          authRepositoryProvider.overrideWithValue(authRepo),
          questionRepositoryProvider.overrideWithValue(FakeQuestionRepository()),
          attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PixelTheme.light(),
            home: const AuthView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('google_sign_in_button')), findsOneWidget);
      expect(find.text('Continue with Google'), findsOneWidget);

      await tester.tap(find.byKey(const Key('google_sign_in_button')));
      await tester.pumpAndSettle();
      expect(authRepo.googleSignInCalls, 1);

      // Switch to Create Account tab -> label updates & student-account note appears.
      await tester.tap(find.text('Create Account'));
      await tester.pumpAndSettle();
      expect(find.text('Sign Up with Google'), findsOneWidget);
      expect(find.textContaining('Google sign-up creates a Student account'), findsOneWidget);

      // Error from OAuth surfaces in the auth error box.
      authRepo.nextGoogleError = Exception('Google provider not enabled.');
      await tester.tap(find.byKey(const Key('google_sign_in_button')));
      await tester.pumpAndSettle();
      expect(find.text('Google provider not enabled.'), findsOneWidget);
    });

    testWidgets('hides Google Sign-In button in Local Demo Mode', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          authRepositoryProvider.overrideWithValue(LocalAuthRepository()),
          questionRepositoryProvider.overrideWithValue(FakeQuestionRepository()),
          attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PixelTheme.light(),
            home: const AuthView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('google_sign_in_button')), findsNothing);
      expect(find.byKey(const Key('auth_privacy_link')), findsOneWidget);
      expect(find.byKey(const Key('auth_terms_link')), findsOneWidget);
    });
  });
}
