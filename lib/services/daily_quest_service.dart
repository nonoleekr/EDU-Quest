import '../models/daily_quest.dart';
import '../models/question.dart';

class DailyAnswerOutcome {
  const DailyAnswerOutcome({
    required this.tile,
    required this.points,
    required this.isCorrect,
  });

  final DailyTile tile;
  final int points;
  final bool isCorrect;
}

/// Pure, deterministic business logic for EduQuest's Wordle-style Daily Quest.
/// Uses `Asia/Kuala_Lumpur` (UTC+8, no DST) calendar dates so every player
/// worldwide shares the exact same daily 5-question gauntlet.
class DailyQuestService {
  static const Duration mytOffset = Duration(hours: 8);
  static const int questionsPerDaily = 5;
  static const String defaultShareUrl = 'https://eduquest-quiz-2026.web.app/daily';

  /// Day #1 epoch (`2026-12-01` MYT = Daily Quest #1; `2026-12-31` = #31).
  static final DateTime epochDateUtc = DateTime.utc(2026, 12, 1);

  /// Formats [now] as `YYYY-MM-DD` in `Asia/Kuala_Lumpur` (UTC+8).
  static String mytDateString([DateTime? now]) {
    final myt = (now ?? DateTime.now()).toUtc().add(mytOffset);
    final y = myt.year.toString().padLeft(4, '0');
    final m = myt.month.toString().padLeft(2, '0');
    final d = myt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Parses `YYYY-MM-DD` into a pure UTC midnight [DateTime].
  static DateTime parseDateYmd(String dateYmd) {
    final parts = dateYmd.split('-');
    if (parts.length != 3) return epochDateUtc;
    return DateTime.utc(
      int.tryParse(parts[0]) ?? 2026,
      int.tryParse(parts[1]) ?? 12,
      int.tryParse(parts[2]) ?? 1,
    );
  }

  /// Returns the sequential Daily Quest number (`#1`, `#2`, ...) for [dateYmd].
  static int questNumberForDate(String dateYmd) {
    final diff = parseDateYmd(dateYmd).difference(epochDateUtc).inDays;
    return diff >= 0 ? diff + 1 : 1;
  }

  /// Duration remaining until the next Daily Quest unlocks at `00:00 MYT`.
  static Duration timeUntilNextQuestMyt([DateTime? now]) {
    final myt = (now ?? DateTime.now()).toUtc().add(mytOffset);
    final nextMidnight = DateTime.utc(myt.year, myt.month, myt.day + 1);
    final remaining = nextMidnight.difference(myt);
    return remaining.isNegative ? Duration.zero : remaining;
  }

  /// Formats a countdown duration as `HH:MM:SS`.
  static String formatCountdown(Duration d) {
    final totalSec = d.inSeconds < 0 ? 0 : d.inSeconds;
    final h = (totalSec ~/ 3600).toString().padLeft(2, '0');
    final m = ((totalSec % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  /// Deterministically builds today's 5-stage Daily Quest from [bank] using
  /// [dateYmd] as the seed. Guarantees every player sees the same 5 questions
  /// on the same MYT day even offline or when no cloud row is scheduled.
  static DailyQuest buildDeterministicDailyQuest({
    required String dateYmd,
    required List<Question> bank,
  }) {
    final questNumber = questNumberForDate(dateYmd);
    if (bank.isEmpty) {
      return DailyQuest(
        questDate: dateYmd,
        questNumber: questNumber,
        title: 'Daily Quest #$questNumber',
        questions: const [],
      );
    }

    // Sort deterministically by ID/text first so bank ordering never drifts.
    final sorted = List<Question>.from(bank)
      ..sort((a, b) {
        final byId = a.id.compareTo(b.id);
        return byId != 0 ? byId : a.text.compareTo(b.text);
      });

    // FNV-1a 32-bit hash of dateYmd + salt -> deterministic Fisher-Yates shuffle.
    var seed = _fnv1a32('eduquest-daily::$dateYmd');
    for (var i = sorted.length - 1; i > 0; i--) {
      seed = _nextLcg(seed);
      final j = seed % (i + 1);
      final tmp = sorted[i];
      sorted[i] = sorted[j];
      sorted[j] = tmp;
    }

    final count = sorted.length < questionsPerDaily ? sorted.length : questionsPerDaily;
    final stages = [
      for (var i = 0; i < count; i++)
        DailyQuestQuestion(
          question: sorted[i],
          stage: DailyStage.forIndex(i),
          timeLimitSec: DailyStage.forIndex(i).timeLimitSec,
          multiplier: DailyStage.forIndex(i).multiplier,
        ),
    ];

    return DailyQuest(
      questDate: dateYmd,
      questNumber: questNumber,
      title: 'Daily Quest #$questNumber',
      questions: stages,
      isCloud: false,
    );
  }

  /// Scores a single Daily Quest answer, matching `006_daily_quest.sql`:
  /// - Base `1000` pts + linear speed bonus `0..500` pts over `timeLimitSec`
  /// - Multiplied by [stage.multiplier] (`2x` on Boss stage)
  /// - Fast tile (`G`) when answered within 40% of time limit; else (`Y`).
  static DailyAnswerOutcome scoreAnswer({
    required bool isCorrect,
    required bool isSkipped,
    required int elapsedMs,
    required DailyStage stage,
    int? timeLimitSecOverride,
    int? multiplierOverride,
  }) {
    if (isSkipped) {
      return const DailyAnswerOutcome(
        tile: DailyTile.skipped,
        points: 0,
        isCorrect: false,
      );
    }
    if (!isCorrect) {
      return const DailyAnswerOutcome(
        tile: DailyTile.wrong,
        points: 0,
        isCorrect: false,
      );
    }

    final limitMs = ((timeLimitSecOverride ?? stage.timeLimitSec) * 1000).clamp(1000, 600000);
    final clampedMs = elapsedMs.clamp(0, limitMs);
    final multiplier = (multiplierOverride ?? stage.multiplier).clamp(1, 5);
    final speedBonus = (500.0 * (1.0 - (clampedMs / limitMs))).round().clamp(0, 500);
    final points = (1000 + speedBonus) * multiplier;
    final fastThresholdMs = (limitMs * 4) ~/ 10;
    final tile = clampedMs <= fastThresholdMs ? DailyTile.fastCorrect : DailyTile.correct;

    return DailyAnswerOutcome(
      tile: tile,
      points: points,
      isCorrect: true,
    );
  }

  /// Computes updated Daily Quest streak stats when completing [questDateYmd].
  static DailyQuestStats nextStreakStats(DailyQuestStats current, String questDateYmd) {
    if (current.lastCompletedDate == questDateYmd) {
      return current;
    }

    int nextStreak;
    if (current.lastCompletedDate == null) {
      nextStreak = 1;
    } else {
      final gap = parseDateYmd(questDateYmd)
          .difference(parseDateYmd(current.lastCompletedDate!))
          .inDays;
      nextStreak = gap == 1 ? current.currentStreak + 1 : 1;
    }

    return DailyQuestStats(
      currentStreak: nextStreak,
      bestStreak: nextStreak > current.bestStreak ? nextStreak : current.bestStreak,
      lastCompletedDate: questDateYmd,
      totalCompleted: current.totalCompleted + 1,
    );
  }

  /// Generates a spoiler-free Wordle-style share card for Discord & chat apps.
  static String buildShareText(
    DailyQuestResult result, {
    String shareUrl = defaultShareUrl,
  }) {
    final pts = _formatNumber(result.score);
    final streakLabel =
        result.streakAfter == 1 ? '1-day streak' : '${result.streakAfter}-day streak';
    return 'EduQuest Daily #${result.questNumber} — ${result.correct}/${result.total} ($pts pts)\n'
        '${result.emojiRow}  Streak: $streakLabel\n'
        '$shareUrl';
  }

  static String _formatNumber(int n) {
    final s = n.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final remaining = s.length - i;
      if (i > 0 && remaining % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  static int _fnv1a32(String input) {
    var hash = 0x811c9dc5;
    for (final unit in input.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }

  static int _nextLcg(int state) => ((state * 1103515245) + 12345) & 0x7fffffff;
}
