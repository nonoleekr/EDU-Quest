import 'dart:convert';

import 'package:eduquest/data/repositories/auth_repository.dart';
import 'package:eduquest/data/repositories/quiz_repository.dart';
import 'package:eduquest/models/quiz.dart';
import 'package:eduquest/models/app_user.dart';
import 'package:eduquest/providers/auth_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

var _nextSubmission = 0;

Future<QuizSubmissionResult> _submit(
  QuizRepository repo,
  String quizId,
  List<int?> answers, {
  String? submissionId,
}) =>
    repo.submitQuizAttempt(
      quizId: quizId,
      studentId: 'student-1',
      studentName: 'Sam',
      selectedIndexes: answers,
      submissionId: submissionId ?? 'submission-${_nextSubmission++}',
    );

const _userId = '00000000-0000-0000-0000-000000000001';

/// A fake Supabase server that records every request the app sends.
class _FakeSupabase {
  final List<http.Request> requests = [];
  List<Map<String, dynamic>> attempts = [];

  /// Before migration 004: no `is_graded` column and no `p_submission_id`.
  bool oldDatabase = false;
  bool profilesDown = false;

  late final SupabaseClient client = SupabaseClient(
    'http://localhost',
    'test-key',
    authOptions: const AuthClientOptions(
      autoRefreshToken: false,
      authFlowType: AuthFlowType.implicit,
    ),
    httpClient: MockClient((request) async {
      requests.add(request);
      final path = request.url.path;
      Object? body = [];
      var status = 200;
      if (path.startsWith('/auth/v1/')) {
        body = _session();
      } else if (path == '/rest/v1/profiles' && profilesDown) {
        status = 503;
        body = {'message': 'Service unavailable'};
      } else if (path == '/rest/v1/profiles') {
        body = {
          'id': _userId,
          'display_name': 'Sam',
          'role': 'student',
          'xp': 40,
          'streak': 1,
          'high_score_percent': 100,
        };
      } else if (path == '/rest/v1/quiz_attempts') {
        final gradedOnly = request.url.queryParameters['is_graded'] == 'eq.true';
        if (gradedOnly && oldDatabase) {
          status = 400;
          body = {'code': '42703', 'message': 'column quiz_attempts.is_graded does not exist'};
        } else {
          body = gradedOnly ? attempts.where((a) => a['is_graded'] == true).toList() : attempts;
        }
      } else if (path == '/rest/v1/rpc/submit_quiz_attempt') {
        final params = jsonDecode(request.body) as Map;
        if (oldDatabase && params.containsKey('p_submission_id')) {
          status = 404;
          body = {'code': 'PGRST202', 'message': 'Could not find the function'};
        } else {
          body = {
            'attempt_id': params['p_submission_id'] ?? 'made-by-server',
            'correct': 1,
            'incorrect': 0,
            'skipped': 0,
            'total': 1,
            'percent': 100,
            'xp_earned': 20,
            'review': <Object>[],
          };
        }
      }
      return http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json'},
        request: request,
      );
    }),
  );

  Iterable<http.Request> get profileWrites =>
      requests.where((r) => r.url.path == '/rest/v1/profiles' && r.method != 'GET');

  static Map<String, dynamic> _session() {
    String part(Object value) =>
        base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    final expiry = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
    return {
      'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': _userId, 'exp': expiry})}.c2ln',
      'token_type': 'bearer',
      'expires_in': 3600,
      'refresh_token': 'refresh',
      'user': {
        'id': _userId,
        'aud': 'authenticated',
        'email': 'sam@example.com',
        'app_metadata': <String, dynamic>{},
        'user_metadata': {'display_name': 'Sam', 'role': 'student'},
        'created_at': '2026-12-01T00:00:00Z',
      },
    };
  }
}

void main() {
  group('Demo mode', () {
    test('only the first attempt earns XP and reaches the teacher', () async {
      final repo = LocalQuizRepository();
      final first = await _submit(repo, 'quiz-sample-101', [null, null, null]);
      final retake = await _submit(repo, 'quiz-sample-101', [1, 1, 1]);

      expect(first.isGraded, isTrue);
      expect(retake.isGraded, isFalse);
      expect(retake.correct, 3);
      expect(retake.xpEarned, 0);
      final seenByTeacher = await repo.getAttemptsForQuiz('quiz-sample-101');
      expect(seenByTeacher.map((a) => a.correct), [0]);
    });

    test('sending the same submission again returns the saved result', () async {
      final repo = LocalQuizRepository();
      final first = await _submit(repo, 'quiz-sample-101', [1, 1, 1], submissionId: 'run-1');
      final again = await _submit(repo, 'quiz-sample-101', [1, 1, 1], submissionId: 'run-1');

      expect(again.isGraded, isTrue);
      expect(again.xpEarned, first.xpEarned);
      expect(await repo.getAttemptsForStudent('student-1'), hasLength(1));
    });

    test('a quiz past its due date refuses answers', () async {
      final repo = LocalQuizRepository();
      final quiz = await repo.createQuiz(
        teacherId: 'teacher-demo-1',
        teacherName: 'Ms. Ada Lovelace',
        title: 'Closed',
        description: '',
        category: '',
        timeLimitSec: 60,
        isPublished: true,
        dueAt: DateTime.now().subtract(const Duration(days: 1)),
      );
      await expectLater(_submit(repo, quiz.id, []), throwsException);
    });
  });

  group('Cloud mode', () {
    test('signing up and finishing a quiz never writes the profile from the app', () async {
      final server = _FakeSupabase();
      final repo = SupabaseAuthRepository(server.client);
      await repo.signUp(
        email: 'sam@example.com',
        password: 'password123',
        displayName: 'Sam',
        role: UserRole.student,
      );
      final user = await repo.updateProfileStats(xp: 99999, streak: 99, highScorePercent: 100);

      expect(server.profileWrites, isEmpty);
      expect(user?.xp, 40, reason: 'XP comes from the server');
    });

    test('a failed profile refresh does not undo a finished quiz', () async {
      final server = _FakeSupabase();
      final auth = AuthController(SupabaseAuthRepository(server.client));
      await auth.signUp(
        email: 'sam@example.com',
        password: 'password123',
        displayName: 'Sam',
        role: UserRole.student,
      );
      server.profilesDown = true;
      await auth.syncStats(xp: 20, streak: 1, highScorePercent: 100);

      expect(auth.state.user?.displayName, 'Sam');
    });

    Map<String, dynamic> attempt(String id, int correct, bool? graded) => {
          'id': id,
          'quiz_id': 'q',
          'student_id': _userId,
          'answers': [1],
          'correct': correct,
          'incorrect': 0,
          'skipped': 0,
          'total': 2,
          'xp_earned': 0,
          'completed_at': '2026-12-01T00:00:00Z',
          'is_graded': ?graded,
        };

    test('the database, not the app, leaves out practice retakes', () async {
      final server = _FakeSupabase()
        ..attempts = [attempt('retake', 2, false), attempt('first', 1, true)];
      final attempts = await SupabaseQuizRepository(server.client).getAttemptsForQuiz('q');

      expect(attempts.map((a) => a.id), ['first']);
      expect(server.requests.single.url.queryParameters['is_graded'], 'eq.true');
    });

    test('teacher results still load before migration 004', () async {
      final server = _FakeSupabase()
        ..oldDatabase = true
        ..attempts = [attempt('older', 0, null)];
      final attempts = await SupabaseQuizRepository(server.client).getAttemptsForQuiz('q');

      expect(attempts.map((a) => a.id), ['older']);
    });

    test('a submission carries its id to the server', () async {
      final server = _FakeSupabase();
      final result =
          await _submit(SupabaseQuizRepository(server.client), 'q', [1], submissionId: 'run-1');
      expect(result.attemptId, 'run-1');
    });

    test('students can still submit before migration 004', () async {
      final server = _FakeSupabase()..oldDatabase = true;
      final result = await _submit(SupabaseQuizRepository(server.client), 'q', [1]);
      expect(result.xpEarned, 20);
    });
  });
}
