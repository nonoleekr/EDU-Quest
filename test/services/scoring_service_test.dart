import 'package:eduquest/models/question.dart';
import 'package:eduquest/services/scoring_service.dart';
import 'package:flutter_test/flutter_test.dart';

Question _question(int correctIndex) => Question(
      id: 'q',
      category: 'Test',
      text: 'text',
      options: const ['A', 'B', 'C', 'D'],
      correctIndex: correctIndex,
      explanation: 'explanation',
    );

void main() {
  group('ScoringService.calculate', () {
    test('counts correct, incorrect, and skipped answers', () {
      final questions = [_question(0), _question(1), _question(2), _question(3)];
      final result = ScoringService.calculate(
        questions: questions,
        selectedIndexes: [0, 0, 2, null],
      );

      expect(result.correct, 2);
      expect(result.incorrect, 1);
      expect(result.skipped, 1);
      expect(result.total, 4);
      expect(result.percent, 50.0);
    });

    test('feedback tiers match score thresholds', () {
      final questions = List.generate(10, (_) => _question(0));

      List<int?> answersWithCorrect(int correctCount) =>
          List.generate(10, (i) => i < correctCount ? 0 : 1);

      expect(
        ScoringService.calculate(questions: questions, selectedIndexes: answersWithCorrect(9)).feedback,
        'Excellent',
      );
      expect(
        ScoringService.calculate(questions: questions, selectedIndexes: answersWithCorrect(7)).feedback,
        'Good',
      );
      expect(
        ScoringService.calculate(questions: questions, selectedIndexes: answersWithCorrect(5)).feedback,
        'Fair',
      );
      expect(
        ScoringService.calculate(questions: questions, selectedIndexes: answersWithCorrect(2)).feedback,
        'Needs Improvement',
      );
    });

    test('handles an empty question set without dividing by zero', () {
      final result = ScoringService.calculate(questions: const [], selectedIndexes: const []);
      expect(result.total, 0);
      expect(result.percent, 0.0);
      expect(result.feedback, 'Needs Improvement');
    });
  });
}
