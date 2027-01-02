import 'question.dart';
import 'quiz.dart';

/// Per-question outcome tile for the spoiler-free Daily Quest share grid.
enum DailyTile {
  fastCorrect('G', '🟩', 'Fast Correct'),
  correct('Y', '🟨', 'Correct'),
  wrong('R', '🟥', 'Wrong'),
  skipped('S', '⬛', 'Skipped');

  const DailyTile(this.code, this.emoji, this.label);

  final String code;
  final String emoji;
  final String label;

  static DailyTile fromCode(String ch) {
    switch (ch.toUpperCase()) {
      case 'G':
        return DailyTile.fastCorrect;
      case 'Y':
        return DailyTile.correct;
      case 'R':
        return DailyTile.wrong;
      case 'S':
      default:
        return DailyTile.skipped;
    }
  }
}

/// Escalating 5-stage gauntlet structure for every Daily Quest.
enum DailyStage {
  warmup(label: 'Warmup', timeLimitSec: 20, multiplier: 1),
  medium(label: 'Medium', timeLimitSec: 20, multiplier: 1),
  hard(label: 'Hard', timeLimitSec: 20, multiplier: 1),
  speed(label: 'Speed Round', timeLimitSec: 12, multiplier: 1),
  boss(label: 'Boss 2x', timeLimitSec: 20, multiplier: 2);

  const DailyStage({
    required this.label,
    required this.timeLimitSec,
    required this.multiplier,
  });

  final String label;
  final int timeLimitSec;
  final int multiplier;

  static DailyStage forIndex(int index) {
    switch (index) {
      case 0:
        return DailyStage.warmup;
      case 1:
        return DailyStage.medium;
      case 2:
        return DailyStage.hard;
      case 3:
        return DailyStage.speed;
      default:
        return DailyStage.boss;
    }
  }

  static DailyStage fromName(String? raw, int fallbackIndex) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'warmup':
        return DailyStage.warmup;
      case 'medium':
        return DailyStage.medium;
      case 'hard':
        return DailyStage.hard;
      case 'speed':
        return DailyStage.speed;
      case 'boss':
        return DailyStage.boss;
      default:
        return forIndex(fallbackIndex);
    }
  }
}

class DailyQuestQuestion {
  const DailyQuestQuestion({
    required this.question,
    required this.stage,
    required this.timeLimitSec,
    required this.multiplier,
  });

  final Question question;
  final DailyStage stage;
  final int timeLimitSec;
  final int multiplier;
}

class DailyQuest {
  const DailyQuest({
    required this.questDate,
    required this.questNumber,
    required this.title,
    required this.questions,
    this.isCloud = false,
  });

  /// Calendar date in `Asia/Kuala_Lumpur` (`YYYY-MM-DD`).
  final String questDate;
  final int questNumber;
  final String title;
  final List<DailyQuestQuestion> questions;
  final bool isCloud;
}

class DailyQuestResult {
  const DailyQuestResult({
    required this.questDate,
    required this.questNumber,
    required this.title,
    required this.tiles,
    required this.correct,
    required this.total,
    required this.score,
    required this.elapsedMs,
    required this.streakAfter,
    this.reviews = const [],
    this.selectedAnswers = const [],
    required this.completedAt,
  });

  final String questDate;
  final int questNumber;
  final String title;
  final List<DailyTile> tiles;
  final int correct;
  final int total;
  final int score;
  final int elapsedMs;
  final int streakAfter;
  final List<QuestionReview> reviews;

  /// Original option indexes selected per stage (null if skipped/timed out).
  final List<int?> selectedAnswers;
  final DateTime completedAt;

  String get tileCodes => tiles.map((t) => t.code).join();
  String get emojiRow => tiles.map((t) => t.emoji).join();

  Map<String, dynamic> toJson() => {
        'quest_date': questDate,
        'quest_number': questNumber,
        'title': title,
        'result_tiles': tileCodes,
        'correct': correct,
        'total': total,
        'score': score,
        'elapsed_ms': elapsedMs,
        'streak_after': streakAfter,
        if (reviews.isNotEmpty) 'reviews': [for (final r in reviews) r.toJson()],
        if (selectedAnswers.isNotEmpty) 'selected_answers': selectedAnswers,
        'completed_at': completedAt.toIso8601String(),
      };

  factory DailyQuestResult.fromJson(Map<String, dynamic> json) {
    final codes = (json['result_tiles'] as String?) ?? '';
    final rawReviews = (json['reviews'] as List?) ?? const [];
    final rawSelected = (json['selected_answers'] as List?) ?? const [];
    return DailyQuestResult(
      questDate: (json['quest_date'] as String?) ?? '',
      questNumber: (json['quest_number'] as num?)?.toInt() ?? 1,
      title: (json['title'] as String?) ?? 'Daily Quest',
      tiles: [for (var i = 0; i < codes.length; i++) DailyTile.fromCode(codes[i])],
      correct: (json['correct'] as num?)?.toInt() ?? 0,
      total: (json['total'] as num?)?.toInt() ?? 5,
      score: (json['score'] as num?)?.toInt() ?? 0,
      elapsedMs: (json['elapsed_ms'] as num?)?.toInt() ?? 0,
      streakAfter: (json['streak_after'] as num?)?.toInt() ?? 1,
      reviews: [
        for (final item in rawReviews)
          if (item is Map) QuestionReview.fromJson(Map<String, dynamic>.from(item)),
      ],
      selectedAnswers: [
        for (final item in rawSelected) item == null ? null : (item as num).toInt(),
      ],
      completedAt: json['completed_at'] != null
          ? DateTime.tryParse(json['completed_at'] as String) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}

class DailyQuestStats {
  const DailyQuestStats({
    this.currentStreak = 0,
    this.bestStreak = 0,
    this.lastCompletedDate,
    this.totalCompleted = 0,
  });

  final int currentStreak;
  final int bestStreak;
  final String? lastCompletedDate;
  final int totalCompleted;

  Map<String, dynamic> toJson() => {
        'current_streak': currentStreak,
        'best_streak': bestStreak,
        'last_completed_date': lastCompletedDate,
        'total_completed': totalCompleted,
      };

  factory DailyQuestStats.fromJson(Map<String, dynamic> json) => DailyQuestStats(
        currentStreak: (json['current_streak'] as num?)?.toInt() ?? 0,
        bestStreak: (json['best_streak'] as num?)?.toInt() ?? 0,
        lastCompletedDate: json['last_completed_date'] as String?,
        totalCompleted: (json['total_completed'] as num?)?.toInt() ?? 0,
      );
}

/// Persisted mid-quest state so refreshing, pressing browser Back, or leaving
/// in-app resumes at the exact stage with wall-clock elapsed time preserved.
class DailyQuestProgress {
  const DailyQuestProgress({
    required this.questDate,
    required this.questNumber,
    required this.isCloud,
    this.questionIds = const [],
    required this.currentStageIndex,
    required this.stageStartedAt,
    required this.stageLocked,
    required this.selectedAnswers,
    required this.perQuestionMs,
    required this.liveTiles,
    required this.runningScore,
    this.lastStagePoints = 0,
  });

  final String questDate;
  final int questNumber;
  final bool isCloud;
  final List<String> questionIds;
  final int currentStageIndex;
  final DateTime stageStartedAt;
  final bool stageLocked;

  /// Original option indexes selected per stage (null if unanswered/timed out).
  final List<int?> selectedAnswers;
  final List<int> perQuestionMs;
  final List<DailyTile?> liveTiles;
  final int runningScore;
  final int lastStagePoints;

  Map<String, dynamic> toJson() => {
        'quest_date': questDate,
        'quest_number': questNumber,
        'is_cloud': isCloud,
        'question_ids': questionIds,
        'current_stage_index': currentStageIndex,
        'stage_started_at': stageStartedAt.toUtc().toIso8601String(),
        'stage_locked': stageLocked,
        'selected_answers': selectedAnswers,
        'per_question_ms': perQuestionMs,
        'live_tiles': [for (final t in liveTiles) t?.code],
        'running_score': runningScore,
        'last_stage_points': lastStagePoints,
      };

  factory DailyQuestProgress.fromJson(Map<String, dynamic> json) {
    final rawQuestionIds = (json['question_ids'] as List?) ?? const [];
    final rawAnswers = (json['selected_answers'] as List?) ?? const [];
    final rawMs = (json['per_question_ms'] as List?) ?? const [];
    final rawTiles = (json['live_tiles'] as List?) ?? const [];
    return DailyQuestProgress(
      questDate: (json['quest_date'] as String?) ?? '',
      questNumber: (json['quest_number'] as num?)?.toInt() ?? 1,
      isCloud: (json['is_cloud'] as bool?) ?? false,
      questionIds: [for (final item in rawQuestionIds) item.toString()],
      currentStageIndex: (json['current_stage_index'] as num?)?.toInt() ?? 0,
      stageStartedAt: json['stage_started_at'] != null
          ? DateTime.tryParse(json['stage_started_at'] as String)?.toUtc() ??
              DateTime.now().toUtc()
          : DateTime.now().toUtc(),
      stageLocked: (json['stage_locked'] as bool?) ?? false,
      selectedAnswers: [
        for (final item in rawAnswers) item == null ? null : (item as num).toInt(),
      ],
      perQuestionMs: [
        for (final item in rawMs) (item as num).toInt(),
      ],
      liveTiles: [
        for (final item in rawTiles)
          item == null ? null : DailyTile.fromCode(item.toString()),
      ],
      runningScore: (json['running_score'] as num?)?.toInt() ?? 0,
      lastStagePoints: (json['last_stage_points'] as num?)?.toInt() ?? 0,
    );
  }
}
