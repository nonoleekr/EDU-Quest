import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/quiz.dart';
import '../../providers/quiz_providers.dart';
import '../../providers/repository_providers.dart';

/// Publishes a draft and tells the teacher which code to share.
/// Returns null when it could not be published.
Future<Quiz?> publishQuiz(BuildContext context, WidgetRef ref, Quiz quiz) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final published =
        await ref.read(quizRepositoryProvider).updateQuiz(quiz.copyWith(isPublished: true));
    if (context.mounted) ref.invalidate(teacherQuizzesProvider);
    messenger.showSnackBar(
      SnackBar(content: Text('Published! Students can join with code ${quiz.joinCode}.')),
    );
    return published;
  } catch (e) {
    debugPrint('Could not publish the quiz: $e');
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not publish the quiz. Please try again.')),
    );
    return null;
  }
}
