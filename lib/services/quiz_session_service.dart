import 'dart:math';

import '../models/question.dart';

class QuizSessionService {
  static const int questionsPerQuiz = 10;
  static const int timeLimitSeconds = 120;

  /// Picks a random, non-repeating set of questions, optionally restricted
  /// to a single category. Falls back to the full bank only when the
  /// requested category has zero questions.
  List<Question> buildSession(
    List<Question> bank, {
    String? category,
    int count = questionsPerQuiz,
    Random? random,
  }) {
    final pool = (category == null || category == 'Mixed')
        ? bank
        : bank.where((q) => q.category == category).toList();
    final source = pool.isNotEmpty ? pool : bank;
    final rng = random ?? Random();
    final shuffled = List<Question>.from(source)..shuffle(rng);
    return shuffled.take(count).toList();
  }
}
