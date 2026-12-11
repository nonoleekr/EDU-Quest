import 'dart:math';

import 'package:eduquest/models/question.dart';
import 'package:eduquest/services/quiz_session_service.dart';
import 'package:flutter_test/flutter_test.dart';

Question _question(String id, String category) => Question(
      id: id,
      category: category,
      text: 'text $id',
      options: const ['A', 'B', 'C', 'D'],
      correctIndex: 0,
      explanation: '',
    );

void main() {
  group('QuizSessionService.buildSession', () {
    final bank = [
      for (var i = 0; i < 5; i++) _question('sci-$i', 'Science'),
      for (var i = 0; i < 5; i++) _question('math-$i', 'Mathematics'),
    ];

    test('returns the requested count of unique questions', () {
      final session = QuizSessionService().buildSession(
        bank,
        count: 6,
        random: Random(1),
      );

      expect(session.length, 6);
      expect(session.map((q) => q.id).toSet().length, 6);
    });

    test('restricts to a single category when there are enough questions', () {
      final session = QuizSessionService().buildSession(
        bank,
        category: 'Science',
        count: 3,
        random: Random(1),
      );

      expect(session.every((q) => q.category == 'Science'), isTrue);
    });

    test('keeps only matching category questions even when pool is smaller than count', () {
      final session = QuizSessionService().buildSession(
        bank,
        category: 'Science',
        count: 8,
        random: Random(1),
      );

      expect(session.length, 5);
      expect(session.every((q) => q.category == 'Science'), isTrue);
    });

    test('falls back to the full bank when category has zero questions', () {
      final session = QuizSessionService().buildSession(
        bank,
        category: 'History',
        count: 6,
        random: Random(1),
      );

      expect(session.length, 6);
    });

    test('null category samples from the whole bank', () {
      final session = QuizSessionService().buildSession(
        bank,
        count: bank.length,
        random: Random(1),
      );

      expect(session.length, bank.length);
    });
  });
}
