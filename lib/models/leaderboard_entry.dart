import 'quiz_attempt.dart';

/// A display-only row derived from a [QuizAttempt] — not persisted on its
/// own, so there is no separate leaderboard store to keep in sync.
class LeaderboardEntry {
  const LeaderboardEntry({
    required this.playerName,
    required this.correct,
    required this.total,
    required this.date,
    this.category = 'Quiz',
    this.isCurrentPlayer = false,
  });

  final String playerName;
  final int correct;
  final int total;
  final DateTime date;
  final String category;
  final bool isCurrentPlayer;

  double get percent => total == 0 ? 0 : (correct / total) * 100;

  factory LeaderboardEntry.fromAttempt(
    QuizAttempt attempt,
    String playerName, {
    bool isCurrentPlayer = true,
  }) {
    return LeaderboardEntry(
      playerName: playerName,
      correct: attempt.correct,
      total: attempt.total,
      date: attempt.date,
      category: attempt.category,
      isCurrentPlayer: isCurrentPlayer,
    );
  }
}
