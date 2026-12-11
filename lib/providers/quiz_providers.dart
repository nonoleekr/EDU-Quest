import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/app_user.dart';
import '../models/question.dart';
import '../models/quiz.dart';
import 'auth_provider.dart';
import 'repository_providers.dart';

/// Holds the active remote quiz bundle when a student joins a teacher quiz by code.
/// Null means the Quiz tab runs offline solo practice from the local Hive bank.
final activeStudentQuizProvider = StateProvider<StudentQuizBundle?>((ref) => null);

/// True while a timed quiz is actively running (not in briefing or results).
final quizInProgressProvider = StateProvider<bool>((ref) => false);

/// Teacher's own quizzes list, refreshable after create/edit/delete.
final teacherQuizzesProvider = FutureProvider<List<Quiz>>((ref) async {
  final user = ref.watch(authProvider).user;
  if (user == null || !user.isTeacher) return const [];
  return ref.watch(quizRepositoryProvider).getTeacherQuizzes(user.id);
});

/// Questions for a specific teacher quiz.
final quizQuestionsProvider = FutureProvider.family<List<Question>, String>((ref, quizId) async {
  return ref.watch(quizRepositoryProvider).getQuizQuestions(quizId);
});

/// All student attempts for a specific quiz (Teacher analytics & per-quiz leaderboard).
final quizAttemptsProvider =
    FutureProvider.family<List<QuizAttemptRecord>, String>((ref, quizId) async {
  return ref.watch(quizRepositoryProvider).getAttemptsForQuiz(quizId);
});

/// Global student XP leaderboard.
final globalLeaderboardProvider = FutureProvider<List<AppUser>>((ref) async {
  return ref.watch(quizRepositoryProvider).getGlobalLeaderboard();
});
