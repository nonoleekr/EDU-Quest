import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local/user_scope.dart';
import '../data/repositories/attempt_repository.dart';
import '../models/quiz_attempt.dart';
import 'auth_provider.dart';
import 'repository_providers.dart';

/// Holds the active learner's personal attempt history, scoped per user ID so
/// switching accounts on a shared device never leaks another learner's runs.
class AttemptsController extends StateNotifier<List<QuizAttempt>> {
  AttemptsController(this._repo, {required this.scopeId})
      : super(_repo.getAllForUser(scopeId));

  final AttemptRepository _repo;
  final String scopeId;

  void addAttempt(QuizAttempt attempt) {
    _repo.addForUser(scopeId, attempt);
    state = _repo.getAllForUser(scopeId);
  }
}

final attemptsProvider = StateNotifierProvider<AttemptsController, List<QuizAttempt>>((ref) {
  final repo = ref.watch(attemptRepositoryProvider);
  final scopeId = ref.watch(authProvider.select((s) => UserScope.scopeIdFor(s.user)));
  return AttemptsController(repo, scopeId: scopeId);
});
