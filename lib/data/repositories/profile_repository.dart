import 'package:hive/hive.dart';

import '../../models/user_profile.dart';
import '../local/hive_boxes.dart';
import '../local/user_scope.dart';

class ProfileRepository {
  Box<UserProfile> get _box => Hive.box<UserProfile>(HiveBoxes.profile);

  UserProfile? getForUser(String scopeId) => _box.get(UserScope.profileKey(scopeId));

  UserProfile getOrCreateForUser(
    String scopeId, {
    String defaultName = 'Player',
  }) {
    final key = UserScope.profileKey(scopeId);
    final existing = _box.get(key);
    if (existing != null) return existing;
    final fresh = UserProfile(name: defaultName);
    _box.put(key, fresh);
    return fresh;
  }

  Future<void> saveForUser(String scopeId, UserProfile profile) =>
      _box.put(UserScope.profileKey(scopeId), profile);

  Future<void> clearForUsers(Iterable<String> scopeIds) async {
    for (final scopeId in scopeIds) {
      await _box.delete(UserScope.profileKey(scopeId));
    }
  }

  UserProfile getOrCreate({String defaultName = 'Player'}) =>
      getOrCreateForUser(UserScope.guestScopeId, defaultName: defaultName);

  Future<void> save(UserProfile profile) =>
      saveForUser(UserScope.guestScopeId, profile);
}
