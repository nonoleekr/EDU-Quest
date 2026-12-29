import 'package:eduquest/data/local/demo_store.dart';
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
  final List<QuizAttempt> _attempts = [];

  @override
  Future<void> add(QuizAttempt attempt) async => _attempts.add(attempt);

  @override
  List<QuizAttempt> getAll() => List.unmodifiable(_attempts);
}

class FakeProfileRepository implements ProfileRepository {
  UserProfile? _profile;

  @override
  UserProfile getOrCreate({String defaultName = 'Player'}) {
    return _profile ??= UserProfile(name: defaultName);
  }

  @override
  Future<void> save(UserProfile profile) async => _profile = profile;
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
