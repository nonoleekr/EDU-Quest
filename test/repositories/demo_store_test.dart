import 'package:eduquest/data/repositories/auth_repository.dart';
import 'package:eduquest/data/repositories/quiz_repository.dart';
import 'package:eduquest/models/app_user.dart';
import 'package:eduquest/models/question.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_repositories.dart';

void main() {
  late FakeDemoStore store;
  setUp(() => store = FakeDemoStore());

  /// New repositories on the same store, which is what a page refresh does.
  LocalAuthRepository auth() => LocalAuthRepository(store: store);
  LocalQuizRepository quizzes() => LocalQuizRepository(store: store);

  Future<AppUser> signInStudent(LocalAuthRepository repo) =>
      repo.signIn(email: 'student@eduquest.demo', password: 'password123');

  test('a refresh keeps the person signed in, with their XP', () async {
    final before = auth();
    await signInStudent(before);
    await before.updateProfileStats(
      xp: 60,
      streak: 2,
      lastActiveDate: DateTime(2026, 12, 26),
      highScorePercent: 100,
    );

    final user = auth().currentUser!;
    expect([user.id, user.xp, user.streak, user.highScorePercent], ['student-demo-1', 60, 2, 100]);
    expect(user.lastActiveDate, DateTime(2026, 12, 26));
    expect(auth().getAllUsersSync().singleWhere((u) => u.isStudent).xp, 60);
  });

  test('a refresh keeps a guest a guest', () async {
    await auth().continueAsGuestStudent();
    expect(auth().currentUser!.isGuest, isTrue);
  });

  test('a refresh after signing out stays signed out', () async {
    final before = auth();
    await signInStudent(before);
    await before.signOut();
    expect(auth().currentUser, isNull);
  });

  test('a refresh keeps quizzes, questions and graded results', () async {
    final before = quizzes();
    final quiz = await before.createQuiz(
      teacherId: 'teacher-demo-1',
      teacherName: 'Ms. Ada Lovelace',
      title: 'Loops',
      description: 'For and while',
      category: 'Computing Basics',
      timeLimitSec: 90,
      isPublished: true,
    );
    await before.saveQuizQuestion(
      quiz.id,
      Question(
        id: '',
        category: 'Computing Basics',
        text: 'Which loop checks first?',
        options: const ['while', 'do-while'],
        correctIndex: 0,
        explanation: 'while checks before each pass.',
      ),
    );
    Future<bool> submit(LocalQuizRepository repo, String id) async => (await repo.submitQuizAttempt(
          quizId: quiz.id,
          studentId: 'student-demo-1',
          studentName: 'Alex Rivera',
          selectedIndexes: [null],
          submissionId: id,
        ))
            .isGraded;
    expect(await submit(before, 'first'), isTrue);

    final after = quizzes();
    final saved = (await after.getTeacherQuizzes('teacher-demo-1')).first;
    expect(
      [saved.id, saved.title, saved.description, saved.joinCode, saved.timeLimitSec, saved.isPublished, saved.questionCount],
      [quiz.id, 'Loops', 'For and while', quiz.joinCode, 90, true, 1],
    );
    expect(saved.createdAt, quiz.createdAt);
    final question = (await after.getQuizQuestions(quiz.id)).single;
    expect(
      [question.text, question.options, question.correctIndex, question.explanation],
      ['Which loop checks first?', ['while', 'do-while'], 0, 'while checks before each pass.'],
    );
    final attempt = (await after.getAttemptsForQuiz(quiz.id)).single;
    expect([attempt.studentName, attempt.answers, attempt.skipped], ['Alex Rivera', [null], 1]);
    expect(await submit(after, 'second'), isFalse, reason: 'a retake after a refresh is still practice');
  });

  test('a refresh keeps edits and deletions', () async {
    final before = quizzes();
    final sample = (await before.getTeacherQuizzes('teacher-demo-1')).single;
    await before.updateQuiz(sample.copyWith(isPublished: false));
    await before.deleteQuizQuestion(sample.id, 'q-101-1');
    final after = quizzes();
    final kept = (await after.getTeacherQuizzes('teacher-demo-1')).single;
    expect([kept.isPublished, kept.questionCount], [false, 2]);

    await after.deleteQuiz(sample.id);
    expect(await quizzes().getTeacherQuizzes('teacher-demo-1'), isEmpty);
  });

  group('an account created in demo mode', () {
    Future<AppUser> create(LocalAuthRepository repo, {String password = 'my-real-password'}) =>
        repo.signUp(
          email: 'mei@example.com',
          password: password,
          displayName: 'Mei',
          role: UserRole.teacher,
        );

    test('never has its password saved', () async {
      await create(auth());
      expect(store.values.values.join(), contains('mei@example.com'));
      expect(store.values.values.join(), isNot(contains('my-real-password')));
    });

    test('can be opened again after a refresh and a sign-out', () async {
      final user = await create(auth());
      final after = auth();
      expect(after.currentUser!.id, user.id);
      await after.signOut();

      await expectLater(
        after.signIn(email: 'mei@example.com', password: 'my-real-password'),
        throwsA(predicate((e) => '$e'.contains('Create Account'))),
      );
      expect((await create(after, password: 'another-one')).id, user.id);
    });
  });

  test('damaged saved data starts a fresh demo', () async {
    for (final broken in ['not json', '{}', '[]', '{"quizzes":[{}]}', '{"users":[{}]}']) {
      store.values['auth'] = broken;
      store.values['quizzes'] = broken;
      expect(auth().currentUser, isNull);
      await signInStudent(auth());
      expect(await quizzes().joinQuizByCode('EDU101'), isNotNull, reason: broken);
    }
  });
}
