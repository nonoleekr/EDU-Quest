import 'dart:convert';

import 'package:eduquest/data/repositories/auth_repository.dart';
import 'package:eduquest/data/repositories/quiz_repository.dart';
import 'package:eduquest/models/app_user.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<dynamic> _submit(LocalQuizRepository repo, String quizId, List<int?> answers) =>
    repo.submitQuizAttempt(
      quizId: quizId,
      studentId: 'student-1',
      studentName: 'Sam',
      selectedIndexes: answers,
    );

const _userId = '00000000-0000-0000-0000-000000000001';

/// A fake Supabase server that records every request the app sends.
class _FakeSupabase {
  final List<http.Request> requests = [];
  Object? attempts;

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
      if (path.startsWith('/auth/v1/')) {
        body = _session();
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
        body = attempts;
      }
      return http.Response(
        jsonEncode(body),
        200,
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

    test('practice retakes are left out of the teacher results', () async {
      Map<String, dynamic> row(String id, int correct, bool? graded) => {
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
      final server = _FakeSupabase()
        ..attempts = [row('retake', 2, false), row('first', 1, true), row('older', 0, null)];
      final attempts = await SupabaseQuizRepository(server.client).getAttemptsForQuiz('q');

      expect(attempts.map((a) => a.id), ['first', 'older']);
    });
  });
}
