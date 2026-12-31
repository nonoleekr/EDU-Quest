import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local/user_scope.dart';
import '../data/repositories/profile_repository.dart';
import '../models/app_user.dart';
import '../models/user_profile.dart';
import '../services/streak_service.dart';
import 'auth_provider.dart';
import 'repository_providers.dart';

class ProfileController extends StateNotifier<UserProfile> {
  ProfileController(
    this._repo, {
    required this.scopeId,
    required UserProfile initialProfile,
  }) : super(initialProfile);

  final ProfileRepository _repo;
  final String scopeId;

  void applyQuizResult({
    required int xpEarned,
    required double percent,
    required DateTime activityTime,
  }) {
    final updated = UserProfile(
      name: state.name,
      xp: state.xp + xpEarned,
      streak: state.streak,
      lastActiveDate: state.lastActiveDate,
      highScorePercent: percent > state.highScorePercent ? percent : state.highScorePercent,
    );
    StreakService.recordActivity(updated, activityTime);
    state = updated;
    _repo.saveForUser(scopeId, updated);
  }

  void reset() {
    final fresh = UserProfile(name: state.name);
    state = fresh;
    _repo.saveForUser(scopeId, fresh);
  }
}

UserProfile _initialProfileFor({
  required ProfileRepository repo,
  required String scopeId,
  required AppUser? user,
  required bool isCloud,
}) {
  // Signed-in cloud accounts display server-authoritative XP and streak.
  if (isCloud && user != null && !user.isGuest) {
    return UserProfile(
      name: user.displayName,
      xp: user.xp,
      streak: user.streak,
      lastActiveDate: user.lastActiveDate,
      highScorePercent: user.highScorePercent,
    );
  }

  final existing = repo.getForUser(scopeId);
  if (existing != null) {
    return existing;
  }

  // First local load for a demo account: initialize from its own auth record
  // rather than inheriting any other user's local profile.
  if (user != null && !user.isGuest) {
    final seeded = UserProfile(
      name: user.displayName,
      xp: user.xp,
      streak: user.streak,
      lastActiveDate: user.lastActiveDate,
      highScorePercent: user.highScorePercent,
    );
    repo.saveForUser(scopeId, seeded);
    return seeded;
  }

  return repo.getOrCreateForUser(scopeId, defaultName: user?.displayName ?? 'Player');
}

final profileProvider = StateNotifierProvider<ProfileController, UserProfile>((ref) {
  final repo = ref.watch(profileRepositoryProvider);
  final isCloud = ref.watch(isSupabaseConfiguredProvider);
  // Rebuild when the signed-in user changes, or when server-backed stats refresh
  // in Cloud Mode (without rebuilding in local/demo mode mid-update).
  final user = ref.watch(
    authProvider.select((s) {
      final u = s.user;
      if (u == null) return null;
      return isCloud && !u.isGuest
          ? u
          : AppUser(
              id: u.id,
              email: u.email,
              displayName: u.displayName,
              role: u.role,
              isGuest: u.isGuest,
            );
    }),
  );
  final fullUser = ref.read(authProvider).user;
  final scopeId = UserScope.scopeIdFor(user);
  final initial = _initialProfileFor(
    repo: repo,
    scopeId: scopeId,
    user: fullUser,
    isCloud: isCloud,
  );
  return ProfileController(repo, scopeId: scopeId, initialProfile: initial);
});
