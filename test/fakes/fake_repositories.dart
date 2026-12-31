import 'package:eduquest/data/local/demo_store.dart';
import 'package:eduquest/data/local/user_scope.dart';
import 'package:eduquest/data/repositories/attempt_repository.dart';
import 'package:eduquest/data/repositories/profile_repository.dart';
import 'package:eduquest/data/repositories/question_repository.dart';
import 'package:eduquest/models/question.dart';
import 'package:eduquest/models/quiz_attempt.dart';
import 'package:eduquest/models/user_profile.dart';

/// In-memory stand-ins for the Hive-backed repositories, used to keep
/// widget tests fast and free of real disk I/O.
class FakeQuestionRepository implements QuestionRepository {
  final Map<String, Question> _store = {};

  void seedWith(List<Question> questions) {
    for (final q in questions) {
      _store[q.id] = q;
    }
  }

  @override
  Future<void> seedIfEmpty() async {}

  @override
  List<Question> getAll() => _store.values.toList();

  @override
  List<Question> getByCategory(String category) =>
      _store.values.where((q) => q.category == category).toList();

  @override
  List<String> getCategories() => (_store.values.map((q) => q.category).toSet().toList()..sort());

  @override
  Future<void> addQuestion(Question question) async => _store[question.id] = question;

  @override
  Future<void> updateQuestion(Question question) async => _store[question.id] = question;

  @override
  Future<void> deleteQuestion(String id) async => _store.remove(id);

  @override
  List<Question> search(String query) {
    final lower = query.toLowerCase();
    return _store.values.where((q) => q.text.toLowerCase().contains(lower)).toList();
  }
}

class FakeAttemptRepository implements AttemptRepository {
  final Map<String, List<QuizAttempt>> _attemptsByScope = {};

  @override
  Future<void> addForUser(String scopeId, QuizAttempt attempt) async {
    _attemptsByScope.putIfAbsent(scopeId, () => []).add(attempt);
  }

  @override
  List<QuizAttempt> getAllForUser(String scopeId) =>
      List.unmodifiable(_attemptsByScope[scopeId] ?? const []);

  @override
  Future<void> clearForUsers(Iterable<String> scopeIds) async {
    for (final id in scopeIds) {
      _attemptsByScope.remove(id);
    }
  }

  @override
  Future<void> add(QuizAttempt attempt) =>
      addForUser(UserScope.guestScopeId, attempt);

  @override
  List<QuizAttempt> getAll() => getAllForUser(UserScope.guestScopeId);
}

class FakeProfileRepository implements ProfileRepository {
  final Map<String, UserProfile> _profilesByScope = {};

  @override
  UserProfile? getForUser(String scopeId) => _profilesByScope[scopeId];

  @override
  UserProfile getOrCreateForUser(
    String scopeId, {
    String defaultName = 'Player',
  }) {
    return _profilesByScope.putIfAbsent(
      scopeId,
      () => UserProfile(name: defaultName),
    );
  }

  @override
  Future<void> saveForUser(String scopeId, UserProfile profile) async {
    _profilesByScope[scopeId] = profile;
  }

  @override
  Future<void> clearForUsers(Iterable<String> scopeIds) async {
    for (final id in scopeIds) {
      _profilesByScope.remove(id);
    }
  }

  @override
  UserProfile getOrCreate({String defaultName = 'Player'}) =>
      getOrCreateForUser(UserScope.guestScopeId, defaultName: defaultName);

  @override
  Future<void> save(UserProfile profile) =>
      saveForUser(UserScope.guestScopeId, profile);
}

class FakeDemoStore implements DemoStore {
  final Map<String, String> values = {};

  @override
  String? read(String key) => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> clear() async => values.clear();
}
