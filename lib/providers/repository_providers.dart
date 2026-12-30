import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/local/demo_store.dart';
import '../data/repositories/attempt_repository.dart';
import '../data/repositories/auth_repository.dart';
import '../data/repositories/profile_repository.dart';
import '../data/repositories/question_repository.dart';
import '../data/repositories/quiz_repository.dart';
import '../data/repositories/study_guide_repository.dart';

/// True when Supabase was initialized with valid `--dart-define` credentials.
final isSupabaseConfiguredProvider = Provider<bool>((ref) => false);

/// Where demo mode saves its data. Null keeps it in memory, as in tests.
final demoStoreProvider = Provider<DemoStore?>((ref) => null);

/// Where on-device study guides (including student solo guides) are stored.
final studyGuideStoreProvider = Provider<DemoStore?>((ref) => null);

final questionRepositoryProvider = Provider<QuestionRepository>((ref) => QuestionRepository());
final attemptRepositoryProvider = Provider<AttemptRepository>((ref) => AttemptRepository());
final profileRepositoryProvider = Provider<ProfileRepository>((ref) => ProfileRepository());

/// Always local Hive storage — used for student solo-practice guides in all modes.
final localStudyGuideRepositoryProvider = Provider<LocalStudyGuideRepository>(
  (ref) => LocalStudyGuideRepository(store: ref.watch(studyGuideStoreProvider)),
);

/// Teacher study guides: Supabase when cloud mode is active, otherwise local Hive.
final studyGuideRepositoryProvider = Provider<StudyGuideRepository>((ref) {
  final useSupabase = ref.watch(isSupabaseConfiguredProvider);
  if (useSupabase) {
    return SupabaseStudyGuideRepository(Supabase.instance.client);
  }
  return ref.watch(localStudyGuideRepositoryProvider);
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final useSupabase = ref.watch(isSupabaseConfiguredProvider);
  if (useSupabase) {
    return SupabaseAuthRepository(Supabase.instance.client);
  }
  return LocalAuthRepository(store: ref.watch(demoStoreProvider));
});

final quizRepositoryProvider = Provider<QuizRepository>((ref) {
  final useSupabase = ref.watch(isSupabaseConfiguredProvider);
  if (useSupabase) {
    return SupabaseQuizRepository(Supabase.instance.client);
  }
  return LocalQuizRepository(
    authRepository: ref.watch(authRepositoryProvider),
    store: ref.watch(demoStoreProvider),
    studyGuideRepository: ref.watch(localStudyGuideRepositoryProvider),
  );
});
