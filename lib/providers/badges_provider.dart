import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/gamification_service.dart';
import 'attempts_provider.dart';
import 'profile_provider.dart';

final badgesProvider = Provider<List<BadgeStatus>>((ref) {
  final profile = ref.watch(profileProvider);
  final attempts = ref.watch(attemptsProvider);
  return GamificationService.evaluateBadges(profile: profile, attempts: attempts);
});
