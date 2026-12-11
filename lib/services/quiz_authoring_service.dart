import 'dart:math';

import '../models/question.dart';
import '../models/quiz.dart';

/// Pure-Dart helpers for teacher quiz authoring, duplicate checks (ported from
/// SOQS), join-code generation, and CSV grade export.
class QuizAuthoringService {
  static const _joinCodeChars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  static String generateJoinCode({int length = 6, Random? random}) {
    final rng = random ?? Random();
    return List.generate(
      length,
      (_) => _joinCodeChars[rng.nextInt(_joinCodeChars.length)],
    ).join();
  }

  /// Case-insensitive duplicate question check (excluding [ignoreQuestionId]
  /// when editing an existing question).
  static bool isDuplicateQuestion(
    String candidateText,
    List<Question> existing, {
    String? ignoreQuestionId,
  }) {
    final normalized = candidateText.trim().toLowerCase();
    if (normalized.isEmpty) return false;
    return existing.any(
      (q) => q.id != ignoreQuestionId && q.text.trim().toLowerCase() == normalized,
    );
  }

  static String? validateQuestionDraft({
    required String text,
    required List<String> options,
    required int correctIndex,
    required List<Question> existing,
    String? ignoreQuestionId,
  }) {
    if (text.trim().isEmpty) {
      return 'Question Prompt is required.';
    }
    if (options.length < 2 || options.any((o) => o.trim().isEmpty)) {
      return 'All answer options must be filled in.';
    }
    if (correctIndex < 0 || correctIndex >= options.length) {
      return 'Please select a valid correct answer.';
    }
    if (isDuplicateQuestion(text, existing, ignoreQuestionId: ignoreQuestionId)) {
      return 'This question already exists in this quiz.';
    }
    return null;
  }

  /// Generates a CSV report of student attempts for teacher grading export.
  static String exportAttemptsCsv(Quiz quiz, List<QuizAttemptRecord> attempts) {
    final buffer = StringBuffer();
    buffer.writeln('Quiz,Student,Correct,Incorrect,Skipped,Total,Percent,XP,CompletedAt');
    for (final a in attempts) {
      final safeQuiz = _escapeCsv(quiz.title);
      final safeStudent = _escapeCsv(a.studentName);
      buffer.writeln(
        '$safeQuiz,$safeStudent,${a.correct},${a.incorrect},${a.skipped},'
        '${a.total},${a.percent.toStringAsFixed(1)},${a.xpEarned},'
        '${a.completedAt.toIso8601String()}',
      );
    }
    return buffer.toString();
  }

  static String _escapeCsv(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }
}
