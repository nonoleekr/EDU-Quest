import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/local/demo_store.dart';
import '../data/local/user_scope.dart';
import '../data/repositories/daily_quest_repository.dart';
import '../models/daily_quest.dart';
import '../services/discord/discord_activity_bridge.dart';
import 'auth_provider.dart';
import 'repository_providers.dart';

/// On-device store for Daily Quest completion history and daily streaks.
final dailyQuestStoreProvider = Provider<DemoStore?>((ref) => null);

/// Runtime Discord Activity iframe metadata (standalone outside Discord).
final discordActivityContextProvider = Provider<DiscordActivityContext>(
  (ref) => DiscordActivityBridge.detect(),
);

/// Current user storage scope for Daily Quest (`'guest'` or signed-in user ID).
final dailyQuestScopeIdProvider = Provider<String>(
  (ref) => ref.watch(authProvider.select((s) => UserScope.scopeIdFor(s.user))),
);

/// Signed-in, non-guest user ID (null for guests and signed-out visitors).
final dailyQuestSignedInUserIdProvider = Provider<String?>(
  (ref) => ref.watch(
    authProvider.select((s) {
      final u = s.user;
      if (u == null || u.isGuest) return null;
      return u.id;
    }),
  ),
);

final dailyQuestRepositoryProvider = Provider<DailyQuestRepository>((ref) {
  final useSupabase = ref.watch(isSupabaseConfiguredProvider);
  return DailyQuestRepository(
    questionRepository: ref.watch(questionRepositoryProvider),
    store: ref.watch(dailyQuestStoreProvider),
    supabaseClient: useSupabase ? Supabase.instance.client : null,
  );
});

/// Overridable clock provider for deterministic Daily Quest tests.
final dailyQuestNowProvider = Provider<DateTime Function()>((ref) => DateTime.now);

final todayDailyQuestProvider = FutureProvider<
    ({
      DailyQuest quest,
      DailyQuestResult? existingResult,
      DailyQuestProgress? inProgress,
    })>((ref) async {
  final now = ref.watch(dailyQuestNowProvider)();
  final scopeId = ref.watch(dailyQuestScopeIdProvider);
  final signedInUserId = ref.watch(dailyQuestSignedInUserIdProvider);
  return ref.watch(dailyQuestRepositoryProvider).loadQuest(
        now: now,
        scopeId: scopeId,
        signedInUserId: signedInUserId,
      );
});
