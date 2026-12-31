import 'package:hive/hive.dart';

import '../../models/quiz_attempt.dart';
import '../local/hive_boxes.dart';
import '../local/user_scope.dart';

class AttemptRepository {
  Box<QuizAttempt> get _box => Hive.box<QuizAttempt>(HiveBoxes.attempts);

  Future<void> addForUser(String scopeId, QuizAttempt attempt) =>
      _box.put(UserScope.attemptKey(scopeId, attempt.id), attempt);

  List<QuizAttempt> getAllForUser(String scopeId) {
    final prefix = UserScope.attemptKeyPrefix(scopeId);
    final results = <QuizAttempt>[];
    for (final key in _box.keys) {
      if (key is String && key.startsWith(prefix)) {
        final attempt = _box.get(key);
        if (attempt != null) results.add(attempt);
      }
    }
    return results;
  }

  Future<void> clearForUsers(Iterable<String> scopeIds) async {
    final prefixes = [for (final id in scopeIds) UserScope.attemptKeyPrefix(id)];
    final toDelete = <dynamic>[];
    for (final key in _box.keys) {
      if (key is String && prefixes.any(key.startsWith)) {
        toDelete.add(key);
      }
    }
    if (toDelete.isNotEmpty) {
      await _box.deleteAll(toDelete);
    }
  }

  Future<void> add(QuizAttempt attempt) =>
      addForUser(UserScope.guestScopeId, attempt);

  List<QuizAttempt> getAll() => getAllForUser(UserScope.guestScopeId);
}
