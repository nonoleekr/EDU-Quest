import 'package:eduquest/models/user_profile.dart';
import 'package:eduquest/services/streak_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('StreakService.recordActivity', () {
    test('starts the streak at 1 on first-ever activity', () {
      final profile = UserProfile(name: 'Player');
      StreakService.recordActivity(profile, DateTime(2026, 1, 10));

      expect(profile.streak, 1);
      expect(profile.lastActiveDate, DateTime(2026, 1, 10));
    });

    test('does not double-count activity on the same day', () {
      final profile = UserProfile(name: 'Player', streak: 3, lastActiveDate: DateTime(2026, 1, 10));
      StreakService.recordActivity(profile, DateTime(2026, 1, 10, 20));

      expect(profile.streak, 3);
    });

    test('extends the streak when activity happens the next day', () {
      final profile = UserProfile(name: 'Player', streak: 3, lastActiveDate: DateTime(2026, 1, 10));
      StreakService.recordActivity(profile, DateTime(2026, 1, 11));

      expect(profile.streak, 4);
    });

    test('resets the streak to 1 when a day is missed', () {
      final profile = UserProfile(name: 'Player', streak: 5, lastActiveDate: DateTime(2026, 1, 10));
      StreakService.recordActivity(profile, DateTime(2026, 1, 13));

      expect(profile.streak, 1);
    });
  });
}
