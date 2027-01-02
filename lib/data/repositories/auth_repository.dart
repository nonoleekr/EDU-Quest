import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/app_user.dart';
import '../local/demo_store.dart';

abstract class AuthRepository {
  AppUser? get currentUser;

  /// True when a persisted cloud session exists on startup and the user's
  /// profile still needs to be fetched before deciding whether to show `/auth`.
  bool get hasPendingSession;

  /// Loads the currently persisted session's user profile (or returns null when
  /// signed out or on an anonymous session). Throws if loading fails while a
  /// named session is active, so the caller can keep the session and offer Retry.
  Future<AppUser?> restoreSession();

  Stream<AppUser?> authStateChanges();

  Future<AppUser> signUp({
    required String email,
    required String password,
    required String displayName,
    required UserRole role,
  });

  Future<AppUser> signIn({
    required String email,
    required String password,
  });

  /// Starts a Google OAuth sign-in / sign-up flow in Cloud Mode.
  Future<void> signInWithGoogle();

  Future<void> signOut();

  Future<AppUser> continueAsGuestStudent();

  /// Called after a quiz. Demo mode stores these numbers itself. In cloud mode
  /// the server has already scored the quiz, so the app only reads them back.
  Future<AppUser?> updateProfileStats({
    required int xp,
    required int streak,
    DateTime? lastActiveDate,
    required double highScorePercent,
  });

  List<AppUser> getAllUsersSync();
}

/// Multi-role auth repository used when Supabase env vars are not configured
/// (and in widget tests), pre-seeded with a demo Teacher and Student. With a
/// [store], people stay signed in after a page refresh.
class LocalAuthRepository implements AuthRepository {
  LocalAuthRepository({this.store}) {
    _seedDemoAccounts();
    _restore();
  }

  static const _storeKey = 'auth';

  final DemoStore? store;

  final Map<String, _LocalAccount> _accountsByEmail = {};
  final StreamController<AppUser?> _controller = StreamController<AppUser?>.broadcast();
  AppUser? _currentUser;

  void _seedDemoAccounts() {
    const teacher = AppUser(
      id: 'teacher-demo-1',
      email: 'teacher@eduquest.demo',
      displayName: 'Ms. Ada Lovelace',
      role: UserRole.teacher,
    );
    const student = AppUser(
      id: 'student-demo-1',
      email: 'student@eduquest.demo',
      displayName: 'Alex Rivera',
      role: UserRole.student,
      xp: 0,
      streak: 0,
      highScorePercent: 0,
    );
    _accountsByEmail[teacher.email] = _LocalAccount(user: teacher, password: 'password123');
    _accountsByEmail[student.email] = _LocalAccount(user: student, password: 'password123');
  }

  void _restore() {
    final saved = store?.readJson(_storeKey, (json) {
      final current = json['current'] as Map<String, dynamic>?;
      return (
        users: [
          for (final user in json['users'] as List) AppUser.fromJson(user as Map<String, dynamic>),
        ],
        current: current == null ? null : AppUser.fromJson(current),
      );
    });
    if (saved == null) return;
    for (final user in saved.users) {
      _accountsByEmail[user.email] =
          _LocalAccount(user: user, password: _accountsByEmail[user.email]?.password);
    }
    _currentUser = saved.current;
  }

  /// Saves everything except passwords. People reuse real ones, and anyone using
  /// this browser could read them.
  Future<void> _save() async => store?.writeJson(_storeKey, {
        'users': [for (final user in getAllUsersSync()) user.toJson()],
        'current': _currentUser?.toJson(),
      });

  @override
  AppUser? get currentUser => _currentUser;

  @override
  bool get hasPendingSession => false;

  @override
  Future<AppUser?> restoreSession() async => _currentUser;

  @override
  Stream<AppUser?> authStateChanges() => _controller.stream;

  @override
  Future<AppUser> signUp({
    required String email,
    required String password,
    required String displayName,
    required UserRole role,
  }) async {
    final normalized = email.trim().toLowerCase();
    if (normalized.isEmpty || !normalized.contains('@')) {
      throw Exception('Please enter a valid email address.');
    }
    if (password.length < 6) {
      throw Exception('Password must be at least 6 characters.');
    }
    if (displayName.trim().isEmpty) {
      throw Exception('Display name is required.');
    }
    // An account from before a refresh has no password, so creating it again reopens it.
    final existing = _accountsByEmail[normalized];
    if (existing?.password != null) {
      throw Exception('An account with this email already exists.');
    }

    final user = AppUser(
      id: existing?.user.id ?? 'user-${DateTime.now().microsecondsSinceEpoch}',
      email: normalized,
      displayName: displayName.trim(),
      role: role,
    );
    _accountsByEmail[normalized] = _LocalAccount(user: user, password: password);
    _currentUser = user;
    await _save();
    _controller.add(user);
    return user;
  }

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async {
    final normalized = email.trim().toLowerCase();
    final record = _accountsByEmail[normalized];
    if (record != null && record.password == null) {
      throw Exception(
        'Demo mode does not save passwords. Use Create Account with the same email to get back in.',
      );
    }
    if (record == null || record.password != password) {
      throw Exception('Invalid email or password.');
    }
    _currentUser = record.user;
    await _save();
    _controller.add(record.user);
    return record.user;
  }

  @override
  Future<void> signInWithGoogle() async {
    throw Exception('Google Sign-In is only available when connected to Supabase Cloud Mode.');
  }

  @override
  Future<void> signOut() async {
    _currentUser = null;
    await _save();
    _controller.add(null);
  }

  @override
  Future<AppUser> continueAsGuestStudent() async {
    const guest = AppUser(
      id: 'guest-student',
      email: 'guest@local',
      displayName: 'Player',
      role: UserRole.student,
      isGuest: true,
    );
    _currentUser = guest;
    await _save();
    _controller.add(guest);
    return guest;
  }

  @override
  Future<AppUser?> updateProfileStats({
    required int xp,
    required int streak,
    DateTime? lastActiveDate,
    required double highScorePercent,
  }) async {
    final user = _currentUser;
    if (user == null) return null;
    final updated = user.copyWith(
      xp: xp,
      streak: streak,
      lastActiveDate: lastActiveDate,
      highScorePercent: highScorePercent,
    );
    _currentUser = updated;
    final existing = _accountsByEmail[user.email];
    if (existing != null) {
      _accountsByEmail[user.email] = _LocalAccount(user: updated, password: existing.password);
    }
    await _save();
    _controller.add(updated);
    return updated;
  }

  @override
  List<AppUser> getAllUsersSync() => _accountsByEmail.values.map((a) => a.user).toList();
}

class _LocalAccount {
  _LocalAccount({required this.user, required this.password});

  final AppUser user;
  /// Null for an account made before the page was refreshed.
  final String? password;
}

/// Cloud-backed auth repository using Supabase Auth + `profiles` table.
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this._client);

  final SupabaseClient _client;
  AppUser? _cachedUser;

  static bool isAnonymousUser(User user) {
    if (user.isAnonymous) return true;
    final provider = (user.appMetadata['provider'] as String?)?.toLowerCase();
    return provider == 'anonymous' && (user.email ?? '').trim().isEmpty;
  }

  bool get _hasNamedSupabaseSession {
    final authUser = _client.auth.currentUser;
    return authUser != null && !isAnonymousUser(authUser);
  }

  @override
  AppUser? get currentUser => _cachedUser;

  @override
  bool get hasPendingSession => _hasNamedSupabaseSession && _cachedUser == null;

  @override
  Future<AppUser?> restoreSession() async {
    await _refreshCurrentUser();
    return _cachedUser;
  }

  @override
  Stream<AppUser?> authStateChanges() {
    late final StreamController<AppUser?> controller;
    StreamSubscription<AuthState>? sub;

    controller = StreamController<AppUser?>.broadcast(
      onListen: () {
        sub ??= _client.auth.onAuthStateChange.listen((authState) async {
          // Initial session restoration is handled explicitly by restoreSession()
          // so an async initialSession(null) cannot race with an in-flight signIn.
          if (authState.event == AuthChangeEvent.initialSession) return;
          if (authState.event == AuthChangeEvent.signedOut) {
            if (_cachedUser?.isGuest != true) {
              _cachedUser = null;
              if (!controller.isClosed) controller.add(null);
            }
            return;
          }
          final sessionUser = authState.session?.user ?? _client.auth.currentUser;
          if (sessionUser == null || isAnonymousUser(sessionUser)) {
            if (_cachedUser?.isGuest != true) {
              _cachedUser = null;
              if (!controller.isClosed) controller.add(null);
            }
            return;
          }
          try {
            await _refreshCurrentUser();
            if (!controller.isClosed) controller.add(_cachedUser);
          } catch (e, st) {
            if (!controller.isClosed) controller.addError(e, st);
          }
        });
      },
      onCancel: () async {
        await sub?.cancel();
        sub = null;
      },
    );

    return controller.stream;
  }

  Future<void> _refreshCurrentUser() async {
    final authUser = _client.auth.currentUser;
    if (authUser == null || isAnonymousUser(authUser)) {
      if (_cachedUser?.isGuest != true) {
        _cachedUser = null;
      }
      return;
    }

    final requestedId = authUser.id;
    final Map<String, dynamic>? row;
    try {
      row = await _client
          .from('profiles')
          .select()
          .eq('id', requestedId)
          .maybeSingle();
    } catch (_) {
      // Discard errors from a previous user's in-flight request if the active
      // session signed out or switched to another user in the meantime.
      if (_client.auth.currentUser?.id != requestedId) {
        await _refreshCurrentUser();
        return;
      }
      rethrow;
    }

    final currentAfter = _client.auth.currentUser;
    if (currentAfter == null || isAnonymousUser(currentAfter)) {
      if (_cachedUser?.isGuest != true) {
        _cachedUser = null;
      }
      return;
    }
    if (currentAfter.id != requestedId) {
      await _refreshCurrentUser();
      return;
    }

    if (row == null) {
      final meta = currentAfter.userMetadata;
      String? pickMeta(String key) {
        final v = (meta?[key] as String?)?.trim();
        return (v == null || v.isEmpty) ? null : v;
      }

      final emailPrefix = (currentAfter.email ?? '').split('@').first.trim();
      final resolvedName = pickMeta('display_name') ??
          pickMeta('full_name') ??
          pickMeta('name') ??
          (emailPrefix.isNotEmpty ? emailPrefix : 'Learner');
      _cachedUser = AppUser(
        id: currentAfter.id,
        email: currentAfter.email ?? '',
        displayName: resolvedName,
        role: UserRole.fromString(meta?['role'] as String?),
      );
      return;
    }
    _cachedUser = AppUser.fromJson(row, email: currentAfter.email ?? '');
  }

  @override
  Future<AppUser> signUp({
    required String email,
    required String password,
    required String displayName,
    required UserRole role,
  }) async {
    final response = await _client.auth.signUp(
      email: email.trim(),
      password: password,
      data: {'display_name': displayName.trim(), 'role': role.value},
    );
    final authUser = response.user;
    if (authUser == null) {
      throw Exception('Sign up failed. Please check your email and try again.');
    }

    // When Supabase email confirmation is enabled, response.session is null.
    // The DB trigger on auth.users creates the profile row automatically, so
    // skip the authenticated client upsert and prompt the user to confirm.
    if (response.session == null) {
      throw Exception(
        'Account created! Check your email to confirm your account, then sign in.',
      );
    }

    // The same trigger creates the row when no confirmation is needed. The app
    // may not write profiles itself, because that would let it set its own XP.
    final user = AppUser(
      id: authUser.id,
      email: authUser.email ?? email.trim(),
      displayName: displayName.trim(),
      role: role,
    );
    _cachedUser = user;
    return user;
  }

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async {
    await _client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
    await _refreshCurrentUser();
    final user = _cachedUser;
    if (user == null) {
      throw Exception('Could not load user profile after sign in.');
    }
    return user;
  }

  @override
  Future<void> signInWithGoogle() async {
    final redirectTo = kIsWeb && (Uri.base.scheme == 'http' || Uri.base.scheme == 'https')
        ? Uri.base.origin
        : null;
    final launched = await _client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: redirectTo,
    );
    if (!launched) {
      throw Exception('Could not start Google Sign-In. Please try again.');
    }
  }

  @override
  Future<void> signOut() async {
    await _client.auth.signOut();
    _cachedUser = null;
  }

  @override
  Future<AppUser> continueAsGuestStudent() async {
    const guest = AppUser(
      id: 'guest-student',
      email: 'guest@local',
      displayName: 'Player',
      role: UserRole.student,
      isGuest: true,
    );
    _cachedUser = guest;
    return guest;
  }

  @override
  Future<AppUser?> updateProfileStats({
    required int xp,
    required int streak,
    DateTime? lastActiveDate,
    required double highScorePercent,
  }) async {
    final user = _cachedUser;
    if (user == null || user.isGuest) return user;
    await _refreshCurrentUser();
    return _cachedUser;
  }

  @override
  List<AppUser> getAllUsersSync() => _cachedUser != null ? [_cachedUser!] : const [];
}
