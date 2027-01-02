import 'package:hive_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/daily_quest.dart';
import '../../models/question.dart';
import '../../models/quiz.dart';
import '../../services/daily_quest_service.dart';
import '../local/demo_store.dart';
import '../local/user_scope.dart';
import 'auth_repository.dart';
import 'question_repository.dart';

/// Thrown when a cloud Daily Quest submission detects that the signed-in user
/// changed or signed out after the quest started.
class DailyQuestAccountMismatchException implements Exception {
  const DailyQuestAccountMismatchException(this.message);

  final String message;

  @override
  String toString() => message;
}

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

class _ScopedDailyState {
  _ScopedDailyState({
    Map<String, DailyQuestResult>? results,
    this.stats = const DailyQuestStats(),
    this.inProgress,
  }) : resultsByDate = results ?? {};

  final Map<String, DailyQuestResult> resultsByDate;
  DailyQuestStats stats;
  DailyQuestProgress? inProgress;
}

class DailyQuestRepository {
  DailyQuestRepository({
    required this.questionRepository,
    this.store,
    this.supabaseClient,
  });

  final QuestionRepository questionRepository;
  final DemoStore? store;
  final SupabaseClient? supabaseClient;

  final Map<String, _ScopedDailyState> _cacheByScope = {};

  _ScopedDailyState _stateFor(String scopeId) {
    return _cacheByScope.putIfAbsent(scopeId, () => _restoreScope(scopeId));
  }

  _ScopedDailyState _restoreScope(String scopeId) {
    final key = UserScope.dailyQuestKey(scopeId);
    final saved = store?.readJson(key, (json) {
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
      final rawProgress = json['in_progress'];
      final progress = rawProgress is Map
          ? DailyQuestProgress.fromJson(Map<String, dynamic>.from(rawProgress))
          : null;
      return _ScopedDailyState(results: results, stats: stats, inProgress: progress);
    });
    return saved ?? _ScopedDailyState();
  }

  Future<void> _saveScope(String scopeId) async {
    final state = _stateFor(scopeId);
    await store?.writeJson(UserScope.dailyQuestKey(scopeId), {
      'results': {
        for (final entry in state.resultsByDate.entries) entry.key: entry.value.toJson(),
      },
      'stats': state.stats.toJson(),
      if (state.inProgress != null) 'in_progress': state.inProgress!.toJson(),
    });
  }

  DailyQuestStats getStats({String scopeId = UserScope.guestScopeId}) =>
      _stateFor(scopeId).stats;

  DailyQuestResult? getSavedResult(
    String dateYmd, {
    String scopeId = UserScope.guestScopeId,
  }) =>
      _stateFor(scopeId).resultsByDate[dateYmd];

  /// Returns an in-progress Daily Quest record ONLY when it matches [dateYmd]
  /// (yesterday's unfinished attempt never carries over into today).
  DailyQuestProgress? getInProgress(
    String dateYmd, {
    String scopeId = UserScope.guestScopeId,
  }) {
    final progress = _stateFor(scopeId).inProgress;
    if (progress == null || progress.questDate != dateYmd) return null;
    return progress;
  }

  Future<void> saveInProgress(
    DailyQuestProgress progress, {
    String scopeId = UserScope.guestScopeId,
  }) async {
    _stateFor(scopeId).inProgress = progress;
    await _saveScope(scopeId);
  }

  Future<void> clearInProgress({String scopeId = UserScope.guestScopeId}) async {
    _stateFor(scopeId).inProgress = null;
    await _saveScope(scopeId);
  }

  /// Clears saved Daily Quest state ONLY for the specified demo/guest user scopes.
  Future<void> clearForUsers(Iterable<String> scopeIds) async {
    for (final scopeId in scopeIds) {
      _cacheByScope.remove(scopeId);
      await store?.writeJson(UserScope.dailyQuestKey(scopeId), {
        'results': <String, dynamic>{},
        'stats': const DailyQuestStats().toJson(),
      });
    }
  }

  bool _matchesSignedInCloudUser(String? signedInUserId) {
    final client = supabaseClient;
    if (client == null) return false;
    if (signedInUserId == null || signedInUserId.isEmpty) return false;
    final supaUser = client.auth.currentUser;
    if (supaUser == null || SupabaseAuthRepository.isAnonymousUser(supaUser)) {
      return false;
    }
    return supaUser.id == signedInUserId;
  }

  /// Loads today's Daily Quest. Makes cloud `get_daily_quest` calls ONLY when
  /// the app has a signed-in, non-guest user whose id matches
  /// `supabaseClient.auth.currentUser.id`; otherwise uses the local quest.
  Future<({DailyQuest quest, DailyQuestResult? existingResult, DailyQuestProgress? inProgress})>
      loadQuest({
    DateTime? now,
    String scopeId = UserScope.guestScopeId,
    String? signedInUserId,
  }) async {
    final dateYmd = DailyQuestService.mytDateString(now);
    final scoped = _stateFor(scopeId);

    final client = supabaseClient;
    if (client != null && _matchesSignedInCloudUser(signedInUserId)) {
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

            DailyQuestResult? existing = scoped.resultsByDate[quest.questDate];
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
                streakAfter: scoped.stats.currentStreak > 0 ? scoped.stats.currentStreak : 1,
                completedAt: ex['completed_at'] != null
                    ? DateTime.tryParse(ex['completed_at'] as String) ?? DateTime.now()
                    : DateTime.now(),
              );
            }
            return (
              quest: quest,
              existingResult: existing,
              inProgress: existing != null
                  ? null
                  : getInProgress(quest.questDate, scopeId: scopeId),
            );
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
    final existing = scoped.resultsByDate[dateYmd];
    return (
      quest: quest,
      existingResult: existing,
      inProgress: existing != null ? null : getInProgress(dateYmd, scopeId: scopeId),
    );
  }

  /// Submits and persists today's Daily Quest result (enforcing once-per-day
  /// completion and updating the player's Daily Quest streak). Clears any saved
  /// in-progress record ONLY after the final result is stored cleanly.
  Future<DailyQuestResult> submitAttempt({
    required DailyQuest quest,
    required List<int?> selectedIndexes,
    required List<int> perQuestionMs,
    String scopeId = UserScope.guestScopeId,
    String? signedInUserId,
    String? startedByUserId,
  }) async {
    final scoped = _stateFor(scopeId);
    final existing = scoped.resultsByDate[quest.questDate];
    if (existing != null) {
      scoped.inProgress = null;
      await _saveScope(scopeId);
      return existing;
    }

    final totalElapsed = perQuestionMs.fold<int>(0, (sum, ms) => sum + ms);

    if (quest.isCloud) {
      final expectedUserId = startedByUserId ?? signedInUserId;
      if (expectedUserId == null ||
          signedInUserId == null ||
          signedInUserId != expectedUserId ||
          !_matchesSignedInCloudUser(expectedUserId)) {
        throw const DailyQuestAccountMismatchException(
          'Your signed-in account changed during this Daily Quest. Sign back into the original account before submitting.',
        );
      }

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

      scoped.stats = DailyQuestService.nextStreakStats(scoped.stats, quest.questDate);
      final result = DailyQuestResult(
        questDate: quest.questDate,
        questNumber: quest.questNumber,
        title: quest.title,
        tiles: [for (var i = 0; i < codes.length; i++) DailyTile.fromCode(codes[i])],
        correct: (data['correct'] as num).toInt(),
        total: (data['total'] as num).toInt(),
        score: (data['score'] as num).toInt(),
        elapsedMs: totalElapsed,
        streakAfter: scoped.stats.currentStreak,
        reviews: reviews,
        selectedAnswers: List<int?>.from(selectedIndexes),
        completedAt: DateTime.now(),
      );
      scoped.resultsByDate[quest.questDate] = result;
      scoped.inProgress = null;
      await _saveScope(scopeId);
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

    scoped.stats = DailyQuestService.nextStreakStats(scoped.stats, quest.questDate);
    final result = DailyQuestResult(
      questDate: quest.questDate,
      questNumber: quest.questNumber,
      title: quest.title,
      tiles: tiles,
      correct: correct,
      total: quest.questions.length,
      score: score,
      elapsedMs: totalElapsed,
      streakAfter: scoped.stats.currentStreak,
      reviews: reviews,
      selectedAnswers: List<int?>.from(selectedIndexes),
      completedAt: DateTime.now(),
    );
    scoped.resultsByDate[quest.questDate] = result;
    scoped.inProgress = null;
    await _saveScope(scopeId);
    return result;
  }
}
