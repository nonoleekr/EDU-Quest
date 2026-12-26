import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

/// Keeps demo mode's accounts and quizzes on this device, so a page refresh
/// does not end the demo. Cloud mode does not use it.
abstract class DemoStore {
  String? read(String key);
  Future<void> write(String key, String value);
  Future<void> clear();
}

class HiveDemoStore implements DemoStore {
  HiveDemoStore._(this._box);

  final Box<String> _box;

  static Future<HiveDemoStore> open() async => HiveDemoStore._(await Hive.openBox<String>('demo_box'));

  @override
  String? read(String key) => _box.get(key);

  @override
  Future<void> write(String key, String value) => _box.put(key, value);

  @override
  Future<void> clear() => _box.clear();
}

extension DemoStoreJson on DemoStore {
  Future<void> writeJson(String key, Map<String, dynamic> value) => write(key, jsonEncode(value));

  /// Returns null when nothing is saved or it cannot be read, so that a damaged
  /// save starts a fresh demo instead of stopping the app.
  T? readJson<T>(String key, T Function(Map<String, dynamic> json) parse) {
    final saved = read(key);
    if (saved == null) return null;
    try {
      return parse(jsonDecode(saved) as Map<String, dynamic>);
    } catch (e) {
      debugPrint('Ignoring unreadable demo data: $e');
      return null;
    }
  }
}
