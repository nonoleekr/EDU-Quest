import 'dart:math';

import 'package:eduquest/models/question.dart';
import 'package:eduquest/models/quiz.dart';
import 'package:eduquest/services/quiz_authoring_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('QuizAuthoringService', () {
    test('generateJoinCode returns uppercase 6-char code by default', () {
      final code = QuizAuthoringService.generateJoinCode(random: Random(42));
      expect(code.length, 6);
      expect(code, matches(RegExp(r'^[A-Z2-9]{6}$')));
    });

    test('isDuplicateQuestion catches case-insensitive duplicates', () {
      final existing = [
        Question(
          id: 'q1',
          category: 'Computing Basics',
          text: 'What does CPU stand for?',
          options: const ['A', 'B', 'C', 'D'],
          correctIndex: 0,
          explanation: '',
        ),
      ];

      expect(
        QuizAuthoringService.isDuplicateQuestion('  what does cpu stand for? ', existing),
        isTrue,
      );
      expect(
        QuizAuthoringService.isDuplicateQuestion(
          'What does CPU stand for?',
          existing,
          ignoreQuestionId: 'q1',
        ),
        isFalse,
      );
    });

    test('validateQuestionDraft rejects empty prompt, missing option, or duplicate', () {
      final existing = [
        Question(
          id: 'q1',
          category: 'Science',
          text: 'Existing question?',
          options: const ['1', '2', '3', '4'],
          correctIndex: 0,
          explanation: '',
        ),
      ];

      expect(
        QuizAuthoringService.validateQuestionDraft(
          text: '   ',
          options: const ['A', 'B', 'C', 'D'],
          correctIndex: 0,
          existing: existing,
        ),
        isNotNull,
      );

      expect(
        QuizAuthoringService.validateQuestionDraft(
          text: 'Valid?',
          options: const ['A', '', 'C', 'D'],
          correctIndex: 0,
          existing: existing,
        ),
        isNotNull,
      );

      expect(
        QuizAuthoringService.validateQuestionDraft(
          text: 'existing question?',
          options: const ['A', 'B', 'C', 'D'],
          correctIndex: 1,
          existing: existing,
        ),
        contains('already exists'),
      );

      expect(
        QuizAuthoringService.validateQuestionDraft(
          text: 'Brand new question?',
          options: const ['A', 'B', 'C', 'D'],
          correctIndex: 2,
          existing: existing,
        ),
        isNull,
      );
    });

    test('exportAttemptsCsv formats header and rows cleanly', () {
      final quiz = Quiz(
        id: 'quiz-1',
        teacherId: 't1',
        teacherName: 'Teacher',
        title: 'Python, Basics',
        joinCode: 'ABC123',
        createdAt: DateTime(2026, 12, 11),
      );
      final attempts = [
        QuizAttemptRecord(
          id: 'a1',
          quizId: 'quiz-1',
          studentId: 's1',
          studentName: 'Alex Rivera',
          answers: const [1, 1, 0],
          correct: 2,
          incorrect: 1,
          skipped: 0,
          total: 3,
          xpEarned: 40,
          completedAt: DateTime.utc(2026, 12, 11, 10, 0),
        ),
      ];

      final csv = QuizAuthoringService.exportAttemptsCsv(quiz, attempts);
      expect(csv, contains('Quiz,Student,Correct,Incorrect,Skipped,Total,Percent,XP,CompletedAt'));
      expect(csv, contains('"Python, Basics",Alex Rivera,2,1,0,3,66.7,40'));
    });
  });
}
