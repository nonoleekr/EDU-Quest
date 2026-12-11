import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/app_user.dart';

abstract class AuthRepository {
  AppUser? get currentUser;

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

  Future<void> signOut();

  Future<AppUser> continueAsGuestStudent();

  Future<void> updateProfileStats({
    required int xp,
    required int streak,
    DateTime? lastActiveDate,
    required double highScorePercent,
  });

  List<AppUser> getAllUsersSync();
}

/// In-memory multi-role auth repository used when Supabase env vars are not
/// configured (and in widget tests), pre-seeded with a demo Teacher and Student.
class LocalAuthRepository implements AuthRepository {
  LocalAuthRepository() {
    _seedDemoAccounts();
  }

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

  @override
  AppUser? get currentUser => _currentUser;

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
    if (_accountsByEmail.containsKey(normalized)) {
      throw Exception('An account with this email already exists.');
    }

    final user = AppUser(
      id: 'user-${DateTime.now().microsecondsSinceEpoch}',
      email: normalized,
      displayName: displayName.trim(),
      role: role,
    );
    _accountsByEmail[normalized] = _LocalAccount(user: user, password: password);
    _currentUser = user;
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
    if (record == null || record.password != password) {
      throw Exception('Invalid email or password.');
    }
    _currentUser = record.user;
    _controller.add(record.user);
    return record.user;
  }

  @override
  Future<void> signOut() async {
    _currentUser = null;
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
    _controller.add(guest);
    return guest;
  }

  @override
  Future<void> updateProfileStats({
    required int xp,
    required int streak,
    DateTime? lastActiveDate,
    required double highScorePercent,
  }) async {
    final user = _currentUser;
    if (user == null) return;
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
    _controller.add(updated);
  }

  @override
  List<AppUser> getAllUsersSync() => _accountsByEmail.values.map((a) => a.user).toList();
}

class _LocalAccount {
  _LocalAccount({required this.user, required this.password});

  final AppUser user;
  final String password;
}

/// Cloud-backed auth repository using Supabase Auth + `profiles` table.
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this._client);

  final SupabaseClient _client;
  AppUser? _cachedUser;

  @override
  AppUser? get currentUser => _cachedUser;

  @override
  Stream<AppUser?> authStateChanges() async* {
    await _refreshCurrentUser();
    yield _cachedUser;
    await for (final _ in _client.auth.onAuthStateChange) {
      await _refreshCurrentUser();
      yield _cachedUser;
    }
  }

  Future<void> _refreshCurrentUser() async {
    final authUser = _client.auth.currentUser;
    if (authUser == null) {
      _cachedUser = null;
      return;
    }
    final row = await _client
        .from('profiles')
        .select()
        .eq('id', authUser.id)
        .maybeSingle();
    if (row == null) {
      _cachedUser = AppUser(
        id: authUser.id,
        email: authUser.email ?? '',
        displayName: (authUser.userMetadata?['display_name'] as String?) ?? 'Learner',
        role: UserRole.fromString(authUser.userMetadata?['role'] as String?),
      );
      return;
    }
    _cachedUser = AppUser.fromJson(row, email: authUser.email ?? '');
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

    await _client.from('profiles').upsert({
      'id': authUser.id,
      'display_name': displayName.trim(),
      'role': role.value,
    });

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
  Future<void> updateProfileStats({
    required int xp,
    required int streak,
    DateTime? lastActiveDate,
    required double highScorePercent,
  }) async {
    final user = _cachedUser;
    if (user == null || user.isGuest) return;
    await _client.from('profiles').update({
      'xp': xp,
      'streak': streak,
      'last_active_date': lastActiveDate?.toIso8601String(),
      'high_score_percent': highScorePercent,
    }).eq('id', user.id);
    _cachedUser = user.copyWith(
      xp: xp,
      streak: streak,
      lastActiveDate: lastActiveDate,
      highScorePercent: highScorePercent,
    );
  }

  @override
  List<AppUser> getAllUsersSync() => _cachedUser != null ? [_cachedUser!] : const [];
}
