import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Supported browser-CORS-friendly BYOK providers in EduQuest v3 MVP.
enum ByokProvider {
  gemini,
  openRouter,
}

/// Locally stored BYOK configuration. Keys never leave the device to Supabase,
/// and [toString] always redacts the key.
class StoredByokConfig {
  const StoredByokConfig({
    required this.provider,
    required this.apiKey,
    this.customModel,
    this.rememberOnWeb = false,
  });

  final ByokProvider provider;
  final String apiKey;
  final String? customModel;
  final bool rememberOnWeb;

  bool get hasKey => apiKey.trim().isNotEmpty;

  String get maskedKey {
    final trimmed = apiKey.trim();
    if (trimmed.length <= 8) return '****';
    return '${trimmed.substring(0, 4)}...${trimmed.substring(trimmed.length - 4)}';
  }

  Map<String, dynamic> toJson() => {
        'provider': provider.name,
        'apiKey': apiKey,
        if (customModel != null && customModel!.trim().isNotEmpty)
          'customModel': customModel!.trim(),
        'rememberOnWeb': rememberOnWeb,
      };

  factory StoredByokConfig.fromJson(Map<String, dynamic> json) {
    final providerName = (json['provider'] as String?) ?? ByokProvider.gemini.name;
    final provider = ByokProvider.values.firstWhere(
      (p) => p.name == providerName,
      orElse: () => ByokProvider.gemini,
    );
    return StoredByokConfig(
      provider: provider,
      apiKey: (json['apiKey'] as String?) ?? '',
      customModel: json['customModel'] as String?,
      rememberOnWeb: (json['rememberOnWeb'] as bool?) ?? false,
    );
  }

  @override
  String toString() =>
      'StoredByokConfig(provider: ${provider.name}, key: ***REDACTED***, customModel: $customModel, rememberOnWeb: $rememberOnWeb)';
}

abstract class SecretStorageBackend {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class MemorySecretBackend implements SecretStorageBackend {
  final Map<String, String> _store = {};

  @override
  Future<String?> read(String key) async => _store[key];

  @override
  Future<void> write(String key, String value) async => _store[key] = value;

  @override
  Future<void> delete(String key) async => _store.remove(key);
}

class FlutterSecureSecretBackend implements SecretStorageBackend {
  FlutterSecureSecretBackend([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class SharedPrefsSecretBackend implements SecretStorageBackend {
  @override
  Future<String?> read(String key) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(key);
  }

  @override
  Future<void> write(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, value);
  }

  @override
  Future<void> delete(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }
}

/// Manages the user's personal BYOK API key locally.
///
/// - **Android / iOS / Desktop:** stores encrypted via [FlutterSecureStorage].
/// - **Web:** defaults to **session-only (in-memory, cleared on tab close)**.
///   Only persists to browser storage when the user explicitly opts into
///   `rememberOnWeb = true` after seeing the XSS warning.
class AiKeyVault {
  AiKeyVault({
    bool? isWeb,
    SecretStorageBackend? nativeBackend,
    SecretStorageBackend? webPersistentBackend,
  })  : _isWeb = isWeb ?? kIsWeb,
        _nativeBackend = nativeBackend ?? FlutterSecureSecretBackend(),
        _webPersistentBackend = webPersistentBackend ?? SharedPrefsSecretBackend();

  static const String _storageKey = 'eduquest_byok_config_v1';

  final bool _isWeb;
  final SecretStorageBackend _nativeBackend;
  final SecretStorageBackend _webPersistentBackend;
  StoredByokConfig? _sessionConfig;

  bool get isWeb => _isWeb;

  Future<StoredByokConfig?> loadConfig() async {
    if (_sessionConfig != null) return _sessionConfig;

    final raw = _isWeb
        ? await _webPersistentBackend.read(_storageKey)
        : await _nativeBackend.read(_storageKey);
    if (raw == null || raw.trim().isEmpty) return null;

    try {
      final parsed = StoredByokConfig.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
      if (!parsed.hasKey) return null;
      _sessionConfig = parsed;
      return parsed;
    } catch (_) {
      await clearKey();
      return null;
    }
  }

  Future<void> saveConfig(StoredByokConfig config) async {
    final trimmedKey = config.apiKey.trim();
    if (trimmedKey.isEmpty) {
      throw const FormatException('API key cannot be empty.');
    }

    final normalized = StoredByokConfig(
      provider: config.provider,
      apiKey: trimmedKey,
      customModel: config.customModel?.trim().isEmpty ?? true ? null : config.customModel!.trim(),
      rememberOnWeb: _isWeb ? config.rememberOnWeb : false,
    );
    _sessionConfig = normalized;

    final encoded = jsonEncode(normalized.toJson());
    if (_isWeb) {
      if (normalized.rememberOnWeb) {
        await _webPersistentBackend.write(_storageKey, encoded);
      } else {
        // Ensure any previously remembered web key is wiped immediately.
        await _webPersistentBackend.delete(_storageKey);
      }
    } else {
      await _nativeBackend.write(_storageKey, encoded);
    }
  }

  Future<void> clearKey() async {
    _sessionConfig = null;
    if (_isWeb) {
      await _webPersistentBackend.delete(_storageKey);
    } else {
      await _nativeBackend.delete(_storageKey);
    }
  }

  Future<bool> hasKey() async => (await loadConfig())?.hasKey ?? false;
}
