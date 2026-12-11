import '../models/question.dart';

class ScoreResult {
  const ScoreResult({
    required this.correct,
    required this.incorrect,
    required this.skipped,
    required this.total,
    required this.percent,
    required this.feedback,
  });

  final int correct;
  final int incorrect;
  final int skipped;
  final int total;
  final double percent;
  final String feedback;
}

class ScoringService {
  /// [selectedIndexes] must be the same length as [questions]; a null entry
  /// means that question was skipped (e.g. the quiz timer ran out).
  static ScoreResult calculate({
    required List<Question> questions,
    required List<int?> selectedIndexes,
  }) {
    var correct = 0;
    var incorrect = 0;
    var skipped = 0;

    for (var i = 0; i < questions.length; i++) {
      final selected = selectedIndexes[i];
      if (selected == null) {
        skipped++;
      } else if (questions[i].isCorrect(selected)) {
        correct++;
      } else {
        incorrect++;
      }
    }

    final total = questions.length;
    final percent = total == 0 ? 0.0 : (correct / total) * 100;

    return ScoreResult(
      correct: correct,
      incorrect: incorrect,
      skipped: skipped,
      total: total,
      percent: percent,
      feedback: feedbackFor(percent),
    );
  }

  static String feedbackFor(double percent) {
    if (percent >= 90) return 'Excellent';
    if (percent >= 70) return 'Good';
    if (percent >= 50) return 'Fair';
    return 'Needs Improvement';
  }
}
