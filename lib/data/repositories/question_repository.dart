import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:hive/hive.dart';

import '../../models/question.dart';
import '../local/hive_boxes.dart';

class QuestionRepository {
  Box<Question> get _box => Hive.box<Question>(HiveBoxes.questions);

  /// Loads the bundled question bank into Hive on first launch only.
  /// After seeding, Hive is the source of truth so future admin edits
  /// don't require touching the bundled asset.
  Future<void> seedIfEmpty() async {
    if (_box.isNotEmpty) return;
    final raw = await rootBundle.loadString('assets/data/questions.json');
    final data = jsonDecode(raw) as List<dynamic>;
    for (final entry in data) {
      final question = Question.fromJson(entry as Map<String, dynamic>);
      await _box.put(question.id, question);
    }
  }

  List<Question> getAll() => _box.values.toList();

  List<Question> getByCategory(String category) =>
      _box.values.where((q) => q.category == category).toList();

  List<String> getCategories() =>
      (_box.values.map((q) => q.category).toSet().toList()..sort());

  Future<void> addQuestion(Question question) => _box.put(question.id, question);

  Future<void> updateQuestion(Question question) => _box.put(question.id, question);

  Future<void> deleteQuestion(String id) => _box.delete(id);

  List<Question> search(String query) {
    final lower = query.toLowerCase();
    return _box.values.where((q) => q.text.toLowerCase().contains(lower)).toList();
  }
}
