import 'package:hive/hive.dart';

import '../../models/user_profile.dart';
import '../local/hive_boxes.dart';

class ProfileRepository {
  static const _key = 'current_profile';

  Box<UserProfile> get _box => Hive.box<UserProfile>(HiveBoxes.profile);

  UserProfile getOrCreate({String defaultName = 'Player'}) {
    final existing = _box.get(_key);
    if (existing != null) return existing;
    final fresh = UserProfile(name: defaultName);
    _box.put(_key, fresh);
    return fresh;
  }

  Future<void> save(UserProfile profile) => _box.put(_key, profile);
}
