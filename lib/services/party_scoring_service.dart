import '../models/live_room.dart';
import '../widgets/pixel/pixel_sprites.dart';

/// Party Scoring Formula & End-of-Match Superlatives matching `007_live_game_night.sql`:
/// - Correct base: `1000` pts
/// - Speed bonus: `0..500` pts linear decay over `timeLimitSec`
/// - Streak bonus: `+100` (2 streak), `+200` (3 streak), `+300` (4+ streak)
/// - Final Boss Question multiplier: `2x` when enabled.
class PartyScoringService {
  static int calculatePoints({
    required bool isCorrect,
    required int responseMs,
    required int timeLimitSec,
    required int nextStreak,
    required bool isBossQuestion,
  }) {
    if (!isCorrect) return 0;

    final limitMs = (timeLimitSec * 1000).clamp(1000, 600000);
    final clampedMs = responseMs.clamp(0, limitMs);
    final speedBonus = (500.0 * (1.0 - (clampedMs / limitMs))).round().clamp(0, 500);
    final streakBonus = switch (nextStreak) {
      >= 4 => 300,
      3 => 200,
      2 => 100,
      _ => 0,
    };
    final multiplier = isBossQuestion ? 2 : 1;
    return (1000 + speedBonus + streakBonus) * multiplier;
  }

  static List<PartySuperlative> computeSuperlatives(List<LivePlayer> players) {
    if (players.isEmpty) return const [];
    final awards = <PartySuperlative>[];

    // 1. Fastest Fingers (lowest average response time among players with >= 1 correct).
    final responders = players.where((p) => p.correctCount > 0).toList();
    if (responders.isNotEmpty) {
      responders.sort((a, b) {
        final avgA = a.totalResponseMs / a.correctCount;
        final avgB = b.totalResponseMs / b.correctCount;
        return avgA.compareTo(avgB);
      });
      final fastest = responders.first;
      final avgSec = (fastest.totalResponseMs / fastest.correctCount / 1000.0);
      awards.add(
        PartySuperlative(
          title: 'Fastest Fingers',
          winnerName: fastest.displayName,
          detail: '${avgSec.toStringAsFixed(1)}s avg on correct answers',
          sprite: PixelSprite.hourglass,
        ),
      );
    }

    // 2. Streak Master (highest best streak >= 2).
    final streakers = players.where((p) => p.bestStreak >= 2).toList()
      ..sort((a, b) => b.bestStreak.compareTo(a.bestStreak));
    if (streakers.isNotEmpty) {
      final best = streakers.first;
      awards.add(
        PartySuperlative(
          title: 'Streak Master',
          winnerName: best.displayName,
          detail: '${best.bestStreak} correct in a row',
          sprite: PixelSprite.flame,
        ),
      );
    }

    // 3. Sharpshooter (most total correct answers).
    final byCorrect = List<LivePlayer>.from(players)
      ..sort((a, b) => b.correctCount.compareTo(a.correctCount));
    if (byCorrect.first.correctCount > 0) {
      awards.add(
        PartySuperlative(
          title: 'Sharpshooter',
          winnerName: byCorrect.first.displayName,
          detail: '${byCorrect.first.correctCount} right answers',
          sprite: PixelSprite.medal,
        ),
      );
    }

    return awards;
  }
}
