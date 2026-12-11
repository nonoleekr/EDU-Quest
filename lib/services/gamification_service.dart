import '../models/quiz_attempt.dart';
import '../models/user_profile.dart';

class BadgeDefinition {
  const BadgeDefinition({required this.id, required this.name, required this.description});

  final String id;
  final String name;
  final String description;
}

class BadgeStatus {
  const BadgeStatus({required this.badge, required this.unlocked});

  final BadgeDefinition badge;
  final bool unlocked;
}

class GamificationService {
  static const int xpPerLevel = 100;

  static int levelForXp(int xp) => 1 + (xp ~/ xpPerLevel);

  static int xpIntoCurrentLevel(int xp) => xp % xpPerLevel;

  static double levelProgress(int xp) => xpIntoCurrentLevel(xp) / xpPerLevel;

  static const List<BadgeDefinition> allBadges = [
    BadgeDefinition(
      id: 'first_quiz',
      name: 'First Steps',
      description: 'Complete your first quiz.',
    ),
    BadgeDefinition(
      id: 'perfect_score',
      name: 'Perfect Score',
      description: 'Answer every question correctly in a single quiz.',
    ),
    BadgeDefinition(
      id: 'streak_3',
      name: '3-Day Streak',
      description: 'Keep a 3-day learning streak going.',
    ),
    BadgeDefinition(
      id: 'streak_7',
      name: '7-Day Streak',
      description: 'Keep a 7-day learning streak going.',
    ),
    BadgeDefinition(
      id: 'veteran',
      name: 'Quiz Veteran',
      description: 'Complete 20 quizzes.',
    ),
    BadgeDefinition(
      id: 'explorer',
      name: 'Category Explorer',
      description: 'Attempt quizzes in 3 different categories.',
    ),
  ];

  /// Badge unlock state is derived from the already-persisted profile and
  /// attempt history rather than stored separately, so there's nothing to
  /// keep in sync when either changes.
  static List<BadgeStatus> evaluateBadges({
    required UserProfile profile,
    required List<QuizAttempt> attempts,
  }) {
    final categoriesAttempted = attempts.map((a) => a.category).toSet();
    final hasPerfectScore = attempts.any((a) => a.total > 0 && a.correct == a.total);

    final unlocked = <String, bool>{
      'first_quiz': attempts.isNotEmpty,
      'perfect_score': hasPerfectScore,
      'streak_3': profile.streak >= 3,
      'streak_7': profile.streak >= 7,
      'veteran': attempts.length >= 20,
      'explorer': categoriesAttempted.length >= 3,
    };

    return allBadges
        .map((badge) => BadgeStatus(badge: badge, unlocked: unlocked[badge.id] ?? false))
        .toList();
  }
}
