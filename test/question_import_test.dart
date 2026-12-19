import 'dart:async';

import 'package:eduquest/data/repositories/quiz_repository.dart';
import 'package:eduquest/providers/repository_providers.dart';
import 'package:eduquest/theme/pixel_theme.dart';
import 'package:eduquest/views/teacher/question_import_dialog.dart';
import 'package:eduquest/views/teacher/question_manager_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('back does not close the dialog while questions are saving', (tester) async {
    final saving = Completer<void>();
    bool? result;
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        theme: PixelTheme.light(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showDialog<bool>(
              context: context,
              builder: (_) => QuestionImportDialog(existing: const [], onImport: (_) => saving.future),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('import-text')),
      'Question,Option A,Option B,Option C,Option D,Correct\nNew?,1,2,3,4,C\n',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import 1'));
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(QuestionImportDialog), findsOneWidget);

    saving.complete();
    await tester.pumpAndSettle();
    expect(find.byType(QuestionImportDialog), findsNothing);
    expect(result, isTrue);
  });

  for (final size in const [Size(390, 800), Size(1280, 900)]) {
    testWidgets('teacher previews, imports and exports questions at ${size.width}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
        return null;
      });

      final repo = LocalQuizRepository();
      final quiz = (await repo.getTeacherQuizzes('teacher-demo-1')).single;
      await tester.pumpWidget(ProviderScope(
        overrides: [quizRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(theme: PixelTheme.light(), home: QuestionManagerView(quiz: quiz)),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Import or export questions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Import questions'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('import-text')),
        'Question,Option A,Option B,Option C,Option D,Correct\n'
        'Newly imported?,1,2,3,4,C\n'
        'Broken?,1,2,3,4,Z\n',
      );
      await tester.pumpAndSettle();
      expect(find.text('1 question ready, 1 skipped'), findsOneWidget);
      expect(find.textContaining('Question 2:'), findsOneWidget);
      expect(find.text('1. Newly imported?'), findsOneWidget);

      await tester.ensureVisible(find.text('Import 1'));
      await tester.tap(find.text('Import 1'));
      await tester.pumpAndSettle();
      final saved = await repo.getQuizQuestions(quiz.id);
      expect(saved.last.text, 'Newly imported?');
      expect(saved.last.correctIndex, 2);
      expect(saved.last.category, quiz.category);
      expect(find.byKey(const Key('import-text')), findsNothing);

      await tester.tap(find.byTooltip('Import or export questions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy as CSV'));
      await tester.pumpAndSettle();
      expect(copied, contains('Newly imported?,1,2,3,4,C,'));
    });
  }
}
