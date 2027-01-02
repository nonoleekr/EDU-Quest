import 'dart:js_interop';

@JS('window.sessionStorage')
external _JsStorage? get _sessionStorage;

extension type _JsStorage._(JSObject _) implements JSObject {
  external String? getItem(String key);
  external void setItem(String key, String value);
  external void removeItem(String key);
}

const _storageKey = 'eduquest_pending_join_code';
String? _fallbackCode;

String? readPendingJoinCode() {
  try {
    final stored = _sessionStorage?.getItem(_storageKey);
    if (stored != null && stored.trim().isNotEmpty) return stored.trim();
  } catch (_) {
    // Ignore storage quota/privacy restrictions and fall back to memory.
  }
  return _fallbackCode;
}

void writePendingJoinCode(String? code) {
  final trimmed = code?.trim();
  final normalized = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  _fallbackCode = normalized;
  try {
    final storage = _sessionStorage;
    if (storage == null) return;
    if (normalized == null) {
      storage.removeItem(_storageKey);
    } else {
      storage.setItem(_storageKey, normalized);
    }
  } catch (_) {
    // Ignore storage errors; in-memory fallback remains available.
  }
}
