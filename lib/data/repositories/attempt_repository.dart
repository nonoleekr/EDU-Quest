import 'package:hive/hive.dart';

import '../../models/quiz_attempt.dart';
import '../local/hive_boxes.dart';

class AttemptRepository {
  Box<QuizAttempt> get _box => Hive.box<QuizAttempt>(HiveBoxes.attempts);

  Future<void> add(QuizAttempt attempt) => _box.put(attempt.id, attempt);

  List<QuizAttempt> getAll() => _box.values.toList();
}
