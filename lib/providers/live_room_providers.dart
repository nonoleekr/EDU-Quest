import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/repositories/live_room_repository.dart';
import '../data/repositories/party_pack_repository.dart';
import 'repository_providers.dart';

final partyPackRepositoryProvider = Provider<PartyPackRepository>(
  (ref) => PartyPackRepository(),
);

final partyPackCategoriesProvider = FutureProvider<List<String>>((ref) {
  return ref.watch(partyPackRepositoryProvider).getCategories();
});

final liveRoomRepositoryProvider = Provider<LiveRoomRepository>((ref) {
  final useSupabase = ref.watch(isSupabaseConfiguredProvider);
  if (useSupabase) {
    return SupabaseLiveRoomRepository(Supabase.instance.client);
  }
  return LocalLiveRoomRepository();
});
