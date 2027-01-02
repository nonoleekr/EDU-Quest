import 'pending_join_storage_stub.dart'
    if (dart.library.js_interop) 'pending_join_storage_web.dart' as impl;

/// Persists a pending `/join/:code` invite code across auth redirects
/// (including full-page Google OAuth round-trips on web).
class PendingJoinStorage {
  static String? read() => impl.readPendingJoinCode();

  static void write(String? code) => impl.writePendingJoinCode(code);
}
