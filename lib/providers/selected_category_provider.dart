import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Set by the dashboard when the user taps a category card; consumed once by
/// [QuizView] when it builds its next session, then cleared back to null
/// (null / 'Mixed' means "sample from the whole bank").
final selectedCategoryProvider = StateProvider<String?>((ref) => null);

/// Set to `true` when the user explicitly clicks "Start Quiz" (Mixed) or a
/// category card from Home so [QuizView] begins immediately. When `false`
/// (e.g. tapping the Quiz tab in the sidebar), [QuizView] opens its category
/// picker instead of auto-starting a timed quiz.
final autoStartSoloQuizProvider = StateProvider<bool>((ref) => false);
