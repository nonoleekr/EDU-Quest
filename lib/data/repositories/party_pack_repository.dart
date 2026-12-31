import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';

import '../../models/question.dart';

/// Loads EduQuest's bundled casual Party Trivia Pack (`assets/data/party_pack.json`)
/// for instant zero-setup Game Night rounds.
class PartyPackRepository {
  static const String mixedCategory = 'Mixed Chaos';

  List<Question>? _cache;

  Future<List<Question>> loadAll() async {
    if (_cache != null) return _cache!;
    final raw = await rootBundle.loadString('assets/data/party_pack.json');
    final decoded = jsonDecode(raw) as List;
    _cache = [
      for (final item in decoded)
        Question.fromJson(Map<String, dynamic>.from(item as Map)),
    ];
    return _cache!;
  }

  /// Pre-populates in-memory questions (handy for unit/widget tests).
  void seedForTest(List<Question> questions) {
    _cache = List<Question>.from(questions);
  }

  Future<List<String>> getCategories() async {
    final all = await loadAll();
    final set = <String>{for (final q in all) q.category};
    final list = set.toList()..sort();
    return [mixedCategory, ...list];
  }

  Future<List<Question>> buildDeck({
    String category = mixedCategory,
    int count = 8,
    Random? random,
  }) async {
    final all = await loadAll();
    final pool = category == mixedCategory
        ? List<Question>.from(all)
        : all.where((q) => q.category == category).toList();
    pool.shuffle(random ?? Random());
    return pool.take(count.clamp(1, pool.length)).toList();
  }
}
