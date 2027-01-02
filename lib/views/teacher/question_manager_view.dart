import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/question.dart';
import '../../models/quiz.dart';
import '../../providers/quiz_providers.dart';
import '../../providers/repository_providers.dart';
import '../../services/question_transfer_service.dart';
import '../../services/quiz_authoring_service.dart';
import '../../theme/pixel_theme.dart';
import '../../utils/invite_link.dart';
import '../../widgets/pixel/pixel_button.dart';
import '../../widgets/pixel/pixel_panel.dart';
import '../../widgets/pixel/pixel_responsive.dart';
import '../../widgets/pixel/pixel_sprites.dart';
import '../../widgets/pixel/pixel_text_field.dart';
import '../ai/ai_study_forge_view.dart';
import 'publish_quiz.dart';
import 'question_import_dialog.dart';

class QuestionManagerView extends ConsumerStatefulWidget {
  const QuestionManagerView({super.key, required this.quiz});

  final Quiz quiz;

  @override
  ConsumerState<QuestionManagerView> createState() => _QuestionManagerViewState();
}

class _QuestionManagerViewState extends ConsumerState<QuestionManagerView> {
  String _searchQuery = '';
  late Quiz _quiz = widget.quiz;
  bool _publishing = false;

  Future<void> _publish() async {
    setState(() => _publishing = true);
    final published = await publishQuiz(context, ref, _quiz);
    if (!mounted) return;
    setState(() {
      _quiz = published ?? _quiz;
      _publishing = false;
    });
  }

  Widget _buildDraftNotice(PixelThemeTokens tokens, {required bool hasQuestions}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: PixelPanel(
        color: tokens.surfaceAlt,
        padding: const EdgeInsets.all(12),
        child: Wrap(
          spacing: 12,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              hasQuestions
                  ? 'This quiz is a draft. Publish it so students can join.'
                  : 'This quiz is a draft. Add a question, then publish it so students can join.',
              style: PixelTheme.bodyStyle(13, color: tokens.ink, weight: FontWeight.w600),
            ),
            if (hasQuestions)
              PixelButton(
                label: 'Publish Quiz',
                compact: true,
                isLoading: _publishing,
                onPressed: _publishing ? null : _publish,
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final questionsAsync = ref.watch(quizQuestionsProvider(widget.quiz.id));
    final tokens = context.pixel;

    return Scaffold(
      appBar: AppBar(
        title: Text('Questions · ${widget.quiz.title}'),
        actions: [
          if (_quiz.isPublished)
            IconButton(
              key: const Key('question_manager_copy_link_button'),
              tooltip: 'Copy Invite Link',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: const Icon(Icons.link),
              onPressed: () {
                final url = buildQuizInviteLink(_quiz.joinCode);
                Clipboard.setData(ClipboardData(text: url));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Invite link copied! (${_quiz.joinCode})')),
                );
              },
            ),
          IconButton(
            key: const Key('question_manager_ai_forge_button'),
            tooltip: 'AI Study Forge',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: const PixelSpriteIcon(PixelSprite.spark, size: 22),
            onPressed: () async {
              final router = GoRouter.maybeOf(context);
              if (router != null) {
                await router.push(
                  '/ai-forge?quizId=${Uri.encodeComponent(widget.quiz.id)}',
                );
              } else {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AiStudyForgeView(initialQuizId: widget.quiz.id),
                  ),
                );
              }
              ref.invalidate(quizQuestionsProvider(widget.quiz.id));
              ref.invalidate(teacherQuizzesProvider);
            },
          ),
          PopupMenuButton<VoidCallback>(
            tooltip: 'Import or export questions',
            icon: const Icon(Icons.import_export),
            // Duplicates can only be checked once the current questions load.
            enabled: questionsAsync.hasValue,
            onSelected: (action) => action(),
            itemBuilder: (_) {
              final questions = questionsAsync.valueOrNull ?? const <Question>[];
              return [
                PopupMenuItem(
                  value: () => _importQuestions(questions),
                  child: const Text('Import questions'),
                ),
                PopupMenuItem(
                  enabled: questions.isNotEmpty,
                  value: () => _copy('CSV', QuestionTransferService.exportCsv(questions)),
                  child: const Text('Copy as CSV'),
                ),
                PopupMenuItem(
                  enabled: questions.isNotEmpty,
                  value: () => _copy('JSON', QuestionTransferService.exportJson(questions)),
                  child: const Text('Copy as JSON'),
                ),
              ];
            },
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: questionsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => PixelStateBanner(
              icon: const PixelSpriteIcon(PixelSprite.cross, size: 40),
              title: 'Error Loading Questions',
              message: '$e',
            ),
            data: (allQuestions) {
              final filtered = _searchQuery.isEmpty
                  ? allQuestions
                  : allQuestions
                      .where((q) => q.text.toLowerCase().contains(_searchQuery))
                      .toList();

              return Column(
                children: [
                  if (!_quiz.isPublished)
                    _buildDraftNotice(tokens, hasQuestions: allQuestions.isNotEmpty),
                  if (allQuestions.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                      child: TextField(
                        decoration: const InputDecoration(
                          hintText: 'Search questions...',
                          prefixIcon: Icon(Icons.search),
                          isDense: true,
                        ),
                        onChanged: (v) => setState(() => _searchQuery = v.trim().toLowerCase()),
                      ),
                    ),
                  Expanded(
                    child: filtered.isEmpty
                        ? PixelStateBanner(
                            icon: const PixelSpriteIcon(PixelSprite.scroll, size: 44),
                            title: allQuestions.isEmpty ? 'No Questions Yet' : 'No Matches',
                            message: allQuestions.isEmpty
                                ? 'Tap "Add Question" below to add your first question.'
                                : 'No questions match "$_searchQuery".',
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                            itemCount: filtered.length,
                            itemBuilder: (context, index) {
                              final q = filtered[index];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: PixelPanel(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            width: 28,
                                            height: 28,
                                            alignment: Alignment.center,
                                            decoration: BoxDecoration(
                                              color: tokens.gold,
                                              border: Border.all(color: tokens.border, width: 2),
                                            ),
                                            child: Text(
                                              '${index + 1}',
                                              style: PixelTheme.displayStyle(
                                                12,
                                                color: tokens.onGold,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              q.text,
                                              style: PixelTheme.bodyStyle(
                                                15,
                                                color: tokens.ink,
                                                weight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          IconButton(
                                            constraints: const BoxConstraints(
                                              minWidth: 48,
                                              minHeight: 48,
                                            ),
                                            icon: const Icon(Icons.edit_outlined, size: 20),
                                            onPressed: () =>
                                                _openQuestionEditor(allQuestions, existing: q),
                                          ),
                                          IconButton(
                                            constraints: const BoxConstraints(
                                              minWidth: 48,
                                              minHeight: 48,
                                            ),
                                            icon: Icon(
                                              Icons.delete_outline,
                                              size: 20,
                                              color: tokens.danger,
                                            ),
                                            onPressed: () async {
                                              await ref
                                                  .read(quizRepositoryProvider)
                                                  .deleteQuizQuestion(widget.quiz.id, q.id);
                                              ref.invalidate(quizQuestionsProvider(widget.quiz.id));
                                              ref.invalidate(teacherQuizzesProvider);
                                            },
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      for (var i = 0; i < q.options.length; i++)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(vertical: 2),
                                          child: Row(
                                            children: [
                                              if (i == q.correctIndex)
                                                const PixelSpriteIcon(PixelSprite.check, size: 16)
                                              else
                                                Icon(
                                                  Icons.radio_button_unchecked,
                                                  size: 16,
                                                  color: tokens.mutedInk,
                                                ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  q.options[i],
                                                  style: PixelTheme.bodyStyle(
                                                    14,
                                                    color: i == q.correctIndex
                                                        ? tokens.success
                                                        : tokens.ink,
                                                    weight: i == q.correctIndex
                                                        ? FontWeight.w700
                                                        : FontWeight.w400,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          final current = ref.read(quizQuestionsProvider(widget.quiz.id)).valueOrNull ?? const [];
          _openQuestionEditor(current);
        },
        backgroundColor: tokens.primary,
        foregroundColor: tokens.onPrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: BorderSide(color: tokens.border, width: 2),
        ),
        icon: const Icon(Icons.add),
        label: Text(
          'Add Question',
          style: PixelTheme.displayStyle(12, color: tokens.onPrimary),
        ),
      ),
    );
  }

  Future<void> _copy(String format, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Questions copied to clipboard as $format!')),
    );
  }

  Future<void> _importQuestions(List<Question> existing) async {
    final imported = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => QuestionImportDialog(
        existing: existing,
        onImport: (questions) => ref.read(quizRepositoryProvider).addQuizQuestions(
          widget.quiz.id,
          [for (final q in questions) q.copyWith(category: widget.quiz.category)],
        ),
      ),
    );
    if (imported != true || !mounted) return;
    ref.invalidate(quizQuestionsProvider(widget.quiz.id));
    ref.invalidate(teacherQuizzesProvider);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Questions imported!')),
    );
  }

  /// Uses a keyboard-safe scrollable bottom sheet on narrow mobile screens
  /// (per Mobile Design Workflow Stage 4) and a pixel dialog on desktop.
  Future<void> _openQuestionEditor(List<Question> existingList, {Question? existing}) async {
    final textCtrl = TextEditingController(text: existing?.text ?? '');
    final optCtrls = List.generate(
      4,
      (i) => TextEditingController(
        text: (existing != null && i < existing.options.length) ? existing.options[i] : '',
      ),
    );
    final explCtrl = TextEditingController(text: existing?.explanation ?? '');
    int? correctIdx = existing?.correctIndex;
    String? validationError;
    final isNarrow = MediaQuery.sizeOf(context).width < 600;

    Widget buildForm(BuildContext ctx, StateSetter setEditorState) {
      final tokens = ctx.pixel;
      void clearValidation() {
        if (validationError != null) {
          setEditorState(() => validationError = null);
        }
      }
      final isAnswerError =
          validationError == 'Please select a valid correct answer.';

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PixelTextField(
            controller: textCtrl,
            maxLines: 2,
            labelText: 'Question Prompt',
            onChanged: (_) => clearValidation(),
          ),
          const SizedBox(height: 12),
          Text(
            'Select the correct answer:',
            style: PixelTheme.bodyStyle(12, color: tokens.mutedInk, weight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          RadioGroup<int>(
            groupValue: correctIdx,
            onChanged: (v) {
              clearValidation();
              setEditorState(() => correctIdx = v);
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < 4; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Radio<int>(value: i),
                        Expanded(
                          child: PixelTextField(
                            controller: optCtrls[i],
                            labelText: 'Option ${String.fromCharCode(65 + i)}',
                            isDense: true,
                            onChanged: (_) => clearValidation(),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (isAnswerError) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                validationError!,
                key: const Key('question_answer_error'),
                style: PixelTheme.bodyStyle(12, color: tokens.danger, weight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 8),
          ],
          PixelTextField(
            controller: explCtrl,
            maxLines: 2,
            labelText: 'Explanation (shown after submission)',
          ),
          if (validationError != null && !isAnswerError) ...[
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: Text(
                validationError!,
                style: PixelTheme.bodyStyle(12, color: tokens.danger, weight: FontWeight.w600),
              ),
            ),
          ],
        ],
      );
    }

    Future<void> submitSave(BuildContext ctx, StateSetter setEditorState) async {
      final options = optCtrls.map((c) => c.text.trim()).toList();
      final error = QuizAuthoringService.validateQuestionDraft(
        text: textCtrl.text,
        options: options,
        correctIndex: correctIdx ?? -1,
        existing: existingList,
        ignoreQuestionId: existing?.id,
      );
      if (error != null) {
        setEditorState(() => validationError = error);
        return;
      }
      final question = Question(
        id: existing?.id ?? '',
        quizId: widget.quiz.id,
        category: widget.quiz.category,
        text: textCtrl.text.trim(),
        options: options,
        correctIndex: correctIdx!,
        explanation: explCtrl.text.trim(),
        orderIndex: existing?.orderIndex ?? existingList.length,
      );
      await ref.read(quizRepositoryProvider).saveQuizQuestion(widget.quiz.id, question);
      ref.invalidate(quizQuestionsProvider(widget.quiz.id));
      ref.invalidate(teacherQuizzesProvider);
      if (ctx.mounted) Navigator.pop(ctx);
    }

    if (isNarrow) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: context.pixel.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: BorderSide(color: context.pixel.border, width: 2),
        ),
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setEditorState) => Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 16,
              bottom: MediaQuery.viewInsetsOf(ctx).bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    existing == null ? 'Add Question' : 'Edit Question',
                    style: PixelTheme.displayStyle(16, color: ctx.pixel.ink),
                  ),
                  const SizedBox(height: 12),
                  buildForm(ctx, setEditorState),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: PixelButton(
                          label: 'Cancel',
                          variant: PixelButtonVariant.outline,
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: PixelButton(
                          label: 'Save',
                          onPressed: () => submitSave(ctx, setEditorState),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    } else {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setEditorState) => AlertDialog(
            title: Text(
              existing == null ? 'Add Question' : 'Edit Question',
              style: PixelTheme.displayStyle(16, color: ctx.pixel.ink),
            ),
            content: SingleChildScrollView(
              child: SizedBox(width: 440, child: buildForm(ctx, setEditorState)),
            ),
            actions: [
              PixelButton(
                label: 'Cancel',
                compact: true,
                variant: PixelButtonVariant.outline,
                onPressed: () => Navigator.pop(ctx),
              ),
              PixelButton(
                label: 'Save',
                compact: true,
                onPressed: () => submitSave(ctx, setEditorState),
              ),
            ],
          ),
        ),
      );
    }
  }
}
