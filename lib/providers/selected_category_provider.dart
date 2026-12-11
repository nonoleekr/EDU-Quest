import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Set by the dashboard when the user taps a category card; consumed once by
/// [QuizView] when it builds its next session, then cleared back to null
/// (null / 'Mixed' means "sample from the whole bank").
final selectedCategoryProvider = StateProvider<String?>((ref) => null);
