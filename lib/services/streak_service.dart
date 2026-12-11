import '../models/user_profile.dart';

class StreakService {
  /// Updates [profile]'s streak based on real calendar activity, called when
  /// the user completes a quiz. Same-day activity leaves the streak
  /// unchanged, the following day extends it, and any larger gap resets it.
  static void recordActivity(UserProfile profile, DateTime activityTime) {
    final today = _dateOnly(activityTime);
    final last = profile.lastActiveDate;

    if (last == null) {
      profile.streak = 1;
    } else {
      final lastDate = _dateOnly(last);
      final gapDays = today.difference(lastDate).inDays;
      if (gapDays == 0) {
        // Already recorded activity today — streak unchanged.
      } else if (gapDays == 1) {
        profile.streak += 1;
      } else {
        profile.streak = 1;
      }
    }

    profile.lastActiveDate = today;
  }

  static DateTime _dateOnly(DateTime dateTime) =>
      DateTime(dateTime.year, dateTime.month, dateTime.day);
}
