import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/repositories/auth_repository.dart';
import '../models/app_user.dart';
import 'repository_providers.dart';

class AuthState {
  const AuthState({
    this.user,
    this.isLoading = false,
    this.isRestoringSession = false,
    this.sessionRestoreError,
    this.errorMessage,
  });

  final AppUser? user;
  final bool isLoading;
  final bool isRestoringSession;
  final String? sessionRestoreError;
  final String? errorMessage;

  bool get isAuthenticated => user != null;
  bool get hasSessionRestoreError => sessionRestoreError != null;

  AuthState copyWith({
    AppUser? user,
    bool clearUser = false,
    bool? isLoading,
    bool? isRestoringSession,
    String? sessionRestoreError,
    bool clearSessionRestoreError = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return AuthState(
      user: clearUser ? null : (user ?? this.user),
      isLoading: isLoading ?? this.isLoading,
      isRestoringSession: isRestoringSession ?? this.isRestoringSession,
      sessionRestoreError: clearSessionRestoreError
          ? null
          : (sessionRestoreError ?? this.sessionRestoreError),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class AuthController extends StateNotifier<AuthState> {
  AuthController(this._repo)
      : super(
          AuthState(
            user: _repo.currentUser,
            isRestoringSession: _repo.hasPendingSession,
          ),
        ) {
    _authSub = _repo.authStateChanges().listen(
      _onAuthStateEvent,
      onError: _onAuthStateError,
      cancelOnError: false,
    );
    if (_repo.hasPendingSession) {
      unawaited(restoreSession());
    }
  }

  final AuthRepository _repo;
  StreamSubscription<AppUser?>? _authSub;
  int _authOpSeq = 0;

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }

  Future<void> restoreSession() async {
    if (!mounted) return;
    final seq = ++_authOpSeq;
    state = state.copyWith(
      isRestoringSession: true,
      clearSessionRestoreError: true,
    );
    try {
      final user = await _repo.restoreSession();
      if (!mounted || seq != _authOpSeq) return;
      state = AuthState(user: user);
    } catch (e) {
      if (!mounted || seq != _authOpSeq) return;
      state = state.copyWith(
        isRestoringSession: false,
        sessionRestoreError: _formatError(e),
      );
    }
  }

  void _onAuthStateEvent(AppUser? user) {
    if (!mounted) return;
    // Ignore spurious null cloud events while an explicit local guest is active.
    if (user == null && state.user?.isGuest == true) return;
    _authOpSeq++;
    state = AuthState(user: user);
  }

  void _onAuthStateError(Object error, StackTrace _) {
    if (!mounted) return;
    // Keep the currently loaded user if we already have one; otherwise keep the
    // session pending and surface Retry rather than showing the sign-in screen.
    if (state.user != null) return;
    state = state.copyWith(
      isRestoringSession: false,
      sessionRestoreError: _formatError(error),
    );
  }

  String _formatError(Object e) {
    if (e is AuthException) return e.message;
    if (e is PostgrestException) return e.message;
    return e.toString().replaceFirst('Exception: ', '');
  }

  void clearError() {
    if (state.errorMessage != null) {
      state = state.copyWith(clearError: true);
    }
  }

  Future<bool> signUp({
    required String email,
    required String password,
    required String displayName,
    required UserRole role,
  }) async {
    if (displayName.trim().isEmpty) {
      state = state.copyWith(isLoading: false, errorMessage: 'Full name is required.');
      return false;
    }
    final normalizedEmail = email.trim();
    if (normalizedEmail.isEmpty || !normalizedEmail.contains('@')) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Please enter a valid email address.',
      );
      return false;
    }
    if (password.length < 6) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Password must be at least 6 characters.',
      );
      return false;
    }

    _authOpSeq++;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final user = await _repo.signUp(
        email: normalizedEmail,
        password: password,
        displayName: displayName,
        role: role,
      );
      if (!mounted) return true;
      state = AuthState(user: user);
      return true;
    } catch (e) {
      if (!mounted) return false;
      state = state.copyWith(
        isLoading: false,
        errorMessage: _formatError(e),
      );
      return false;
    }
  }

  Future<bool> signIn({
    required String email,
    required String password,
  }) async {
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty && password.isEmpty) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Email and password are required.',
      );
      return false;
    }
    if (trimmedEmail.isEmpty) {
      state = state.copyWith(isLoading: false, errorMessage: 'Please enter your email.');
      return false;
    }
    if (password.isEmpty) {
      state = state.copyWith(isLoading: false, errorMessage: 'Please enter your password.');
      return false;
    }

    _authOpSeq++;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final user = await _repo.signIn(email: trimmedEmail, password: password);
      if (!mounted) return true;
      state = AuthState(user: user);
      return true;
    } catch (e) {
      if (!mounted) return false;
      state = state.copyWith(
        isLoading: false,
        errorMessage: _formatError(e),
      );
      return false;
    }
  }

  Future<bool> signInWithGoogle() async {
    final seq = ++_authOpSeq;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await _repo.signInWithGoogle();
      if (!mounted) return true;
      if (seq == _authOpSeq && state.user == null) {
        state = state.copyWith(isLoading: false);
      }
      return true;
    } catch (e) {
      if (!mounted) return false;
      state = state.copyWith(
        isLoading: false,
        errorMessage: _formatError(e),
      );
      return false;
    }
  }

  Future<void> continueAsGuest() async {
    _authOpSeq++;
    state = state.copyWith(isLoading: true, clearError: true);
    final guest = await _repo.continueAsGuestStudent();
    if (!mounted) return;
    state = AuthState(user: guest);
  }

  Future<void> signOut() async {
    _authOpSeq++;
    await _repo.signOut();
    if (!mounted) return;
    state = const AuthState();
  }

  Future<void> syncStats({
    required int xp,
    required int streak,
    DateTime? lastActiveDate,
    required double highScorePercent,
  }) async {
    if (state.user == null) return;
    try {
      final updated = await _repo.updateProfileStats(
        xp: xp,
        streak: streak,
        lastActiveDate: lastActiveDate,
        highScorePercent: highScorePercent,
      );
      if (updated != null) state = state.copyWith(user: updated);
    } catch (e) {
      // The quiz is already saved, so keep the old numbers until the next refresh.
      debugPrint('Could not refresh the profile: $e');
    }
  }
}

final authProvider = StateNotifierProvider<AuthController, AuthState>(
  (ref) => AuthController(ref.watch(authRepositoryProvider)),
);
