import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repositories/profile_repository.dart';
import '../models/user_profile.dart';
import '../services/streak_service.dart';
import 'repository_providers.dart';

class ProfileController extends StateNotifier<UserProfile> {
  ProfileController(this._repo) : super(_repo.getOrCreate());

  final ProfileRepository _repo;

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
    _repo.save(updated);
  }

  void reset() {
    final fresh = UserProfile(name: state.name);
    state = fresh;
    _repo.save(fresh);
  }
}

final profileProvider = StateNotifierProvider<ProfileController, UserProfile>(
  (ref) => ProfileController(ref.watch(profileRepositoryProvider)),
);
