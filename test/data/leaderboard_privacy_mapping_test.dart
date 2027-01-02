import 'package:eduquest/data/repositories/quiz_repository.dart';
import 'package:eduquest/models/app_user.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SupabaseQuizRepository.leaderboardRowToAppUser', () {
    test('maps privacy-safe RPC row without id, email, role, or timestamps', () {
      final user = SupabaseQuizRepository.leaderboardRowToAppUser(
        {
          'rank': 1,
          'display_name': 'PixelKnight',
          'xp': 1420,
          'streak': 5,
          'high_score_percent': 95.5,
        },
        1,
      );

      expect(user.id, 'leaderboard-1');
      expect(user.email, isEmpty);
      expect(user.displayName, 'PixelKnight');
      expect(user.role, UserRole.student);
      expect(user.xp, 1420);
      expect(user.streak, 5);
      expect(user.highScorePercent, 95.5);
      expect(user.lastActiveDate, isNull);
    });

    test('falls back cleanly when optional fields are missing', () {
      final user = SupabaseQuizRepository.leaderboardRowToAppUser(
        const <String, dynamic>{},
        4,
      );

      expect(user.id, 'leaderboard-4');
      expect(user.displayName, 'Learner');
      expect(user.xp, 0);
      expect(user.streak, 0);
      expect(user.highScorePercent, 0);
    });
  });
}
