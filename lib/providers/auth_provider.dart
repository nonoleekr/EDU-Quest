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
    this.errorMessage,
  });

  final AppUser? user;
  final bool isLoading;
  final String? errorMessage;

  bool get isAuthenticated => user != null;

  AuthState copyWith({
    AppUser? user,
    bool clearUser = false,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
  }) {
    return AuthState(
      user: clearUser ? null : (user ?? this.user),
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class AuthController extends StateNotifier<AuthState> {
  AuthController(this._repo) : super(AuthState(user: _repo.currentUser));

  final AuthRepository _repo;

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

    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final user = await _repo.signUp(
        email: normalizedEmail,
        password: password,
        displayName: displayName,
        role: role,
      );
      state = AuthState(user: user);
      return true;
    } catch (e) {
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

    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final user = await _repo.signIn(email: trimmedEmail, password: password);
      state = AuthState(user: user);
      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: _formatError(e),
      );
      return false;
    }
  }

  Future<void> continueAsGuest() async {
    state = state.copyWith(isLoading: true, clearError: true);
    final guest = await _repo.continueAsGuestStudent();
    state = AuthState(user: guest);
  }

  Future<void> signOut() async {
    await _repo.signOut();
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
