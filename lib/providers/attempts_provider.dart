import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repositories/attempt_repository.dart';
import '../models/quiz_attempt.dart';
import 'repository_providers.dart';

/// Holds the learner's full attempt history. Views that need a capped
/// "top N" (e.g. the leaderboard) slice this themselves rather than the
/// controller hard-coding a limit that would also skew badge counts.
class AttemptsController extends StateNotifier<List<QuizAttempt>> {
  AttemptsController(this._repo) : super(_repo.getAll());

  final AttemptRepository _repo;

  void addAttempt(QuizAttempt attempt) {
    _repo.add(attempt);
    state = _repo.getAll();
  }
}

final attemptsProvider = StateNotifierProvider<AttemptsController, List<QuizAttempt>>(
  (ref) => AttemptsController(ref.watch(attemptRepositoryProvider)),
);
