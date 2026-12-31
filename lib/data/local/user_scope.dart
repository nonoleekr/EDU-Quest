import '../../models/app_user.dart';

/// Resolves per-user local storage scopes so learners sharing a tablet or lab
/// browser never see or overwrite each other's XP, streaks, attempts, or Daily
/// Quest progress.
///
/// Legacy unowned keys (`current_profile`, unprefixed attempt IDs, and
/// `daily_quest_state_v1`) are deliberately left untouched on disk and never
/// assigned to any signed-in user or guest.
class UserScope {
  static const String guestScopeId = 'guest';

  static String scopeIdFor(AppUser? user) {
    if (user == null || user.isGuest) return guestScopeId;
    final id = user.id.trim();
    return id.isEmpty ? guestScopeId : id;
  }

  static String profileKey(String scopeId) => 'profile_v2:$scopeId';

  static String attemptKeyPrefix(String scopeId) => 'attempt_v2:$scopeId:';

  static String attemptKey(String scopeId, String attemptId) =>
      '${attemptKeyPrefix(scopeId)}$attemptId';

  static String dailyQuestKey(String scopeId) => 'daily_quest_v2:$scopeId';
}
