import 'package:eduquest/models/quiz_attempt.dart';
import 'package:eduquest/models/user_profile.dart';
import 'package:eduquest/services/gamification_service.dart';
import 'package:flutter_test/flutter_test.dart';

QuizAttempt _attempt({
  required String category,
  required int correct,
  required int total,
}) {
  return QuizAttempt(
    id: '$category-$correct-$total-${DateTime.now().microsecondsSinceEpoch}',
    date: DateTime(2026, 1, 1),
    category: category,
    correct: correct,
    incorrect: total - correct,
    skipped: 0,
    total: total,
    xpEarned: correct * 20,
  );
}

void main() {
  group('GamificationService levels', () {
    test('levelForXp starts at 1 and increases every 100 XP', () {
      expect(GamificationService.levelForXp(0), 1);
      expect(GamificationService.levelForXp(99), 1);
      expect(GamificationService.levelForXp(100), 2);
      expect(GamificationService.levelForXp(250), 3);
    });

    test('xpIntoCurrentLevel and levelProgress track the remainder', () {
      expect(GamificationService.xpIntoCurrentLevel(250), 50);
      expect(GamificationService.levelProgress(250), 0.5);
    });
  });

  group('GamificationService.evaluateBadges', () {
    test('no badges unlocked for a brand-new profile with no attempts', () {
      final profile = UserProfile(name: 'Player');
      final statuses = GamificationService.evaluateBadges(profile: profile, attempts: const []);

      expect(statuses.every((s) => !s.unlocked), isTrue);
    });

    test('first_quiz and perfect_score unlock after a flawless attempt', () {
      final profile = UserProfile(name: 'Player');
      final attempts = [_attempt(category: 'Science', correct: 10, total: 10)];

      final statuses = GamificationService.evaluateBadges(profile: profile, attempts: attempts);
      final unlockedIds = statuses.where((s) => s.unlocked).map((s) => s.badge.id).toSet();

      expect(unlockedIds, containsAll(['first_quiz', 'perfect_score']));
      expect(unlockedIds.contains('streak_3'), isFalse);
    });

    test('streak badges unlock based on profile.streak', () {
      final profile = UserProfile(name: 'Player', streak: 7);
      final statuses = GamificationService.evaluateBadges(profile: profile, attempts: const []);
      final unlockedIds = statuses.where((s) => s.unlocked).map((s) => s.badge.id).toSet();

      expect(unlockedIds, containsAll(['streak_3', 'streak_7']));
    });

    test('explorer unlocks once 3 distinct categories have been attempted', () {
      final profile = UserProfile(name: 'Player');
      final attempts = [
        _attempt(category: 'Science', correct: 5, total: 10),
        _attempt(category: 'Mathematics', correct: 5, total: 10),
        _attempt(category: 'General Knowledge', correct: 5, total: 10),
      ];

      final statuses = GamificationService.evaluateBadges(profile: profile, attempts: attempts);
      final explorer = statuses.firstWhere((s) => s.badge.id == 'explorer');

      expect(explorer.unlocked, isTrue);
    });

    test('veteran unlocks at 20 completed attempts', () {
      final profile = UserProfile(name: 'Player');
      final attempts = List.generate(20, (_) => _attempt(category: 'Science', correct: 5, total: 10));

      final statuses = GamificationService.evaluateBadges(profile: profile, attempts: attempts);
      final veteran = statuses.firstWhere((s) => s.badge.id == 'veteran');

      expect(veteran.unlocked, isTrue);
    });
  });
}
