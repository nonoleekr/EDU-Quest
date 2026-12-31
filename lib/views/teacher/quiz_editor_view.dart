import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/quiz.dart';
import '../../providers/auth_provider.dart';
import '../../providers/quiz_providers.dart';
import '../../providers/repository_providers.dart';
import '../../theme/pixel_theme.dart';
import '../../widgets/pixel/pixel_button.dart';
import '../../widgets/pixel/pixel_panel.dart';
import '../../widgets/pixel/pixel_responsive.dart';
import '../../widgets/pixel/pixel_sprites.dart';
import '../../widgets/pixel/pixel_text_field.dart';
import 'question_manager_view.dart';

class QuizEditorView extends ConsumerStatefulWidget {
  const QuizEditorView({super.key, this.existingQuiz});

  final Quiz? existingQuiz;

  @override
  ConsumerState<QuizEditorView> createState() => _QuizEditorViewState();
}

class _QuizEditorViewState extends ConsumerState<QuizEditorView> {
  late final TextEditingController _titleController;
  late final TextEditingController _descController;
  late final TextEditingController _categoryController;
  late final TextEditingController _timeLimitController;
  late bool _isPublished;
  bool _saving = false;
  String? _titleError;
  String? _timeLimitError;

  @override
  void initState() {
    super.initState();
    final q = widget.existingQuiz;
    _titleController = TextEditingController(text: q?.title ?? '');
    _descController = TextEditingController(text: q?.description ?? '');
    _categoryController = TextEditingController(text: q?.category ?? 'Computing Basics');
    _timeLimitController = TextEditingController(text: '${q?.timeLimitSec ?? 120}');
    _isPublished = q?.isPublished ?? false;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descController.dispose();
    _categoryController.dispose();
    _timeLimitController.dispose();
    super.dispose();
  }

  Future<void> _save({bool openQuestionsAfter = false}) async {
    final title = _titleController.text.trim();
    final timeLimit = int.tryParse(_timeLimitController.text.trim()) ?? 0;
    setState(() {
      _titleError = title.isEmpty ? 'Quiz title is required.' : null;
      _timeLimitError = timeLimit <= 0 ? 'Enter the seconds as a number above 0.' : null;
    });
    if (_titleError != null || _timeLimitError != null) return;

    setState(() => _saving = true);
    try {
      final repo = ref.read(quizRepositoryProvider);
      final user = ref.read(authProvider).user!;
      final Quiz saved;
      if (widget.existingQuiz == null) {
        saved = await repo.createQuiz(
          teacherId: user.id,
          teacherName: user.displayName,
          title: title,
          description: _descController.text.trim(),
          category: _categoryController.text.trim(),
          timeLimitSec: timeLimit,
          isPublished: _isPublished,
        );
      } else {
        saved = await repo.updateQuiz(
          widget.existingQuiz!.copyWith(
            title: title,
            description: _descController.text.trim(),
            category: _categoryController.text.trim(),
            timeLimitSec: timeLimit,
            isPublished: _isPublished,
          ),
        );
      }

      ref.invalidate(teacherQuizzesProvider);
      if (!mounted) return;
      if (openQuestionsAfter) {
        final router = GoRouter.maybeOf(context);
        if (router != null) {
          router.pushReplacement('/teacher/quiz/questions', extra: saved);
        } else {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => QuestionManagerView(quiz: saved)),
          );
        }
      } else {
        Navigator.of(context).pop(saved);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.existingQuiz != null;
    final tokens = context.pixel;
    return Scaffold(
      appBar: AppBar(
        title: Text(isEditing ? 'Edit Quiz' : 'Create Quiz'),
      ),
      body: PixelResponsiveContainer(
        maxWidth: 680,
        child: PixelPanel(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const PixelSpriteIcon(PixelSprite.scroll, size: 28),
                  const SizedBox(width: 10),
                  Text(
                    isEditing ? 'Edit Quiz' : 'Create Quiz',
                    style: PixelTheme.displayStyle(16, color: tokens.ink),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              PixelTextField(
                controller: _titleController,
                labelText: 'Quiz Title',
                hintText: 'e.g., Week 3 — Python Functions',
                errorText: _titleError,
                onChanged: (_) {
                  if (_titleError != null) setState(() => _titleError = null);
                },
              ),
              const SizedBox(height: 14),
              PixelTextField(
                controller: _descController,
                maxLines: 3,
                labelText: 'Description (optional)',
              ),
              const SizedBox(height: 14),
              PixelTextField(
                controller: _categoryController,
                labelText: 'Category',
                hintText: 'Computing Basics, Science, Mathematics...',
              ),
              const SizedBox(height: 14),
              PixelTextField(
                controller: _timeLimitController,
                keyboardType: TextInputType.number,
                labelText: 'Time Limit (seconds)',
                errorText: _timeLimitError,
                onChanged: (_) {
                  if (_timeLimitError != null) setState(() => _timeLimitError = null);
                },
              ),
              const SizedBox(height: 16),
              PixelPanel(
                color: tokens.surfaceAlt,
                shadowOffset: Offset.zero,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Publish quiz for students',
                    style: PixelTheme.bodyStyle(14, color: tokens.ink, weight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'Published quizzes can be joined via join code.',
                    style: PixelTheme.bodyStyle(12, color: tokens.mutedInk),
                  ),
                  value: _isPublished,
                  onChanged: (v) => setState(() => _isPublished = v),
                ),
              ),
              const SizedBox(height: 20),
              PixelButton(
                label: isEditing ? 'Save Changes' : 'Save & Add Questions',
                isLoading: _saving,
                expand: true,
                onPressed: _saving ? null : () => _save(openQuestionsAfter: !isEditing),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
