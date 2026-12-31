import 'package:hive_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/daily_quest.dart';
import '../../models/question.dart';
import '../../models/quiz.dart';
import '../../services/daily_quest_service.dart';
import '../local/demo_store.dart';
import 'question_repository.dart';

/// Persists Daily Quest results and streaks locally (works for zero-signup
/// guests and offline play).
class HiveDailyQuestStore implements DemoStore {
  HiveDailyQuestStore._(this._box);

  final Box<String> _box;

  static Future<HiveDailyQuestStore> open() async =>
      HiveDailyQuestStore._(await Hive.openBox<String>('daily_quest_box'));

  @override
  String? read(String key) => _box.get(key);

  @override
  Future<void> write(String key, String value) => _box.put(key, value);

  @override
  Future<void> clear() => _box.clear();
}

class DailyQuestRepository {
  DailyQuestRepository({
    required this.questionRepository,
    this.store,
    this.supabaseClient,
  }) {
    _restore();
  }

  static const _storeKey = 'daily_quest_state_v1';

  final QuestionRepository questionRepository;
  final DemoStore? store;
  final SupabaseClient? supabaseClient;

  final Map<String, DailyQuestResult> _resultsByDate = {};
  DailyQuestStats _stats = const DailyQuestStats();

  void _restore() {
    final saved = store?.readJson(_storeKey, (json) {
      final rawResults = json['results'] as Map? ?? const {};
      final results = <String, DailyQuestResult>{};
      for (final entry in rawResults.entries) {
        if (entry.value is Map) {
          results[entry.key.toString()] =
              DailyQuestResult.fromJson(Map<String, dynamic>.from(entry.value as Map));
        }
      }
      final rawStats = json['stats'];
      final stats = rawStats is Map
          ? DailyQuestStats.fromJson(Map<String, dynamic>.from(rawStats))
          : const DailyQuestStats();
      return (results: results, stats: stats);
    });
    if (saved == null) return;
    _resultsByDate
      ..clear()
      ..addAll(saved.results);
    _stats = saved.stats;
  }

  Future<void> _save() async {
    await store?.writeJson(_storeKey, {
      'results': {
        for (final entry in _resultsByDate.entries) entry.key: entry.value.toJson(),
      },
      'stats': _stats.toJson(),
    });
  }

  DailyQuestStats getStats() => _stats;

  DailyQuestResult? getSavedResult(String dateYmd) => _resultsByDate[dateYmd];

  /// Loads today's Daily Quest. When signed into Supabase Cloud Mode, tries
  /// `get_daily_quest` RPC first; falls back deterministically to the curated
  /// local bank so Daily Quest is always playable (including zero-signup guests).
  Future<({DailyQuest quest, DailyQuestResult? existingResult})> loadQuest({
    DateTime? now,
  }) async {
    final dateYmd = DailyQuestService.mytDateString(now);

    final client = supabaseClient;
    if (client != null && client.auth.currentUser != null) {
      try {
        final raw = await client.rpc(
          'get_daily_quest',
          params: {'p_quest_date': dateYmd},
        );
        if (raw is Map) {
          final data = Map<String, dynamic>.from(raw);
          final rawQuestions = (data['questions'] as List?) ?? const [];
          if (rawQuestions.isNotEmpty) {
            final questQuestions = <DailyQuestQuestion>[];
            for (var i = 0; i < rawQuestions.length; i++) {
              final qMap = Map<String, dynamic>.from(rawQuestions[i] as Map);
              final stage = DailyStage.fromName(qMap['stage'] as String?, i);
              questQuestions.add(
                DailyQuestQuestion(
                  question: Question(
                    id: (qMap['id'] as String?) ?? 'dq-$i',
                    category: (qMap['category'] as String?) ?? 'Daily Quest',
                    text: (qMap['text'] as String?) ?? '',
                    options: List<String>.from(qMap['options'] as List),
                    correctIndex: -1, // Stripped server-side until submit_daily_attempt.
                    explanation: '',
                    orderIndex: i,
                  ),
                  stage: stage,
                  timeLimitSec:
                      (qMap['time_limit_sec'] as num?)?.toInt() ?? stage.timeLimitSec,
                  multiplier: (qMap['multiplier'] as num?)?.toInt() ?? stage.multiplier,
                ),
              );
            }

            final quest = DailyQuest(
              questDate: (data['quest_date'] as String?) ?? dateYmd,
              questNumber: (data['quest_number'] as num?)?.toInt() ??
                  DailyQuestService.questNumberForDate(dateYmd),
              title: (data['title'] as String?) ??
                  'Daily Quest #${DailyQuestService.questNumberForDate(dateYmd)}',
              questions: questQuestions,
              isCloud: true,
            );

            DailyQuestResult? existing = _resultsByDate[quest.questDate];
            final rawExisting = data['existing_attempt'];
            if (existing == null && rawExisting is Map) {
              final ex = Map<String, dynamic>.from(rawExisting);
              final codes = (ex['result_tiles'] as String?) ?? '';
              existing = DailyQuestResult(
                questDate: quest.questDate,
                questNumber: quest.questNumber,
                title: quest.title,
                tiles: [for (var i = 0; i < codes.length; i++) DailyTile.fromCode(codes[i])],
                correct: (ex['correct'] as num?)?.toInt() ?? 0,
                total: (ex['total'] as num?)?.toInt() ?? quest.questions.length,
                score: (ex['score'] as num?)?.toInt() ?? 0,
                elapsedMs: (ex['elapsed_ms'] as num?)?.toInt() ?? 0,
                streakAfter: _stats.currentStreak > 0 ? _stats.currentStreak : 1,
                completedAt: ex['completed_at'] != null
                    ? DateTime.tryParse(ex['completed_at'] as String) ?? DateTime.now()
                    : DateTime.now(),
              );
            }
            return (quest: quest, existingResult: existing);
          }
        }
      } catch (_) {
        // Fall through to deterministic local Daily Quest so Daily Quest never breaks.
      }
    }

    final bank = questionRepository.getAll();
    final quest = DailyQuestService.buildDeterministicDailyQuest(
      dateYmd: dateYmd,
      bank: bank,
    );
    return (quest: quest, existingResult: _resultsByDate[dateYmd]);
  }

  /// Submits and persists today's Daily Quest result (enforcing once-per-day
  /// completion and updating the player's Daily Quest streak).
  Future<DailyQuestResult> submitAttempt({
    required DailyQuest quest,
    required List<int?> selectedIndexes,
    required List<int> perQuestionMs,
  }) async {
    final existing = _resultsByDate[quest.questDate];
    if (existing != null) return existing;

    final totalElapsed = perQuestionMs.fold<int>(0, (sum, ms) => sum + ms);

    if (quest.isCloud && supabaseClient != null && supabaseClient!.auth.currentUser != null) {
      final raw = await supabaseClient!.rpc(
        'submit_daily_attempt',
        params: {
          'p_quest_date': quest.questDate,
          'p_answers': selectedIndexes,
          'p_elapsed_ms': totalElapsed,
          'p_per_question_ms': perQuestionMs,
        },
      );
      final data = Map<String, dynamic>.from(raw as Map);
      final codes = (data['result_tiles'] as String?) ?? '';
      final reviews = [
        for (final item in (data['reviews'] as List?) ?? const [])
          QuestionReview.fromJson(Map<String, dynamic>.from(item as Map)),
      ];

      _stats = DailyQuestService.nextStreakStats(_stats, quest.questDate);
      final result = DailyQuestResult(
        questDate: quest.questDate,
        questNumber: quest.questNumber,
        title: quest.title,
        tiles: [for (var i = 0; i < codes.length; i++) DailyTile.fromCode(codes[i])],
        correct: (data['correct'] as num).toInt(),
        total: (data['total'] as num).toInt(),
        score: (data['score'] as num).toInt(),
        elapsedMs: totalElapsed,
        streakAfter: _stats.currentStreak,
        reviews: reviews,
        completedAt: DateTime.now(),
      );
      _resultsByDate[quest.questDate] = result;
      await _save();
      return result;
    }

    // Deterministic local grading (guest / offline / fallback bank).
    final tiles = <DailyTile>[];
    final reviews = <QuestionReview>[];
    var correct = 0;
    var score = 0;

    for (var i = 0; i < quest.questions.length; i++) {
      final dq = quest.questions[i];
      final selected = i < selectedIndexes.length ? selectedIndexes[i] : null;
      final qMs = i < perQuestionMs.length ? perQuestionMs[i] : dq.timeLimitSec * 500;

      final outcome = DailyQuestService.scoreAnswer(
        isCorrect: selected != null && dq.question.isCorrect(selected),
        isSkipped: selected == null,
        elapsedMs: qMs,
        stage: dq.stage,
        timeLimitSecOverride: dq.timeLimitSec,
        multiplierOverride: dq.multiplier,
      );
      tiles.add(outcome.tile);
      score += outcome.points;
      if (outcome.isCorrect) correct += 1;

      reviews.add(
        QuestionReview(
          questionId: dq.question.id,
          correctIndex: dq.question.correctIndex,
          explanation: dq.question.explanation,
        ),
      );
    }

    _stats = DailyQuestService.nextStreakStats(_stats, quest.questDate);
    final result = DailyQuestResult(
      questDate: quest.questDate,
      questNumber: quest.questNumber,
      title: quest.title,
      tiles: tiles,
      correct: correct,
      total: quest.questions.length,
      score: score,
      elapsedMs: totalElapsed,
      streakAfter: _stats.currentStreak,
      reviews: reviews,
      completedAt: DateTime.now(),
    );
    _resultsByDate[quest.questDate] = result;
    await _save();
    return result;
  }
}
