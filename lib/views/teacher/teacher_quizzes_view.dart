import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/quiz.dart';
import '../../providers/quiz_providers.dart';
import '../../providers/repository_providers.dart';
import '../../theme/pixel_theme.dart';
import '../../utils/format.dart';
import '../../utils/invite_link.dart';
import '../../widgets/pixel/pixel_badge.dart';
import '../../widgets/pixel/pixel_button.dart';
import '../../widgets/pixel/pixel_panel.dart';
import '../../widgets/pixel/pixel_responsive.dart';
import '../../widgets/pixel/pixel_sprites.dart';
import '../ai/ai_study_forge_view.dart';
import 'publish_quiz.dart';
import 'question_manager_view.dart';
import 'quiz_analytics_view.dart';
import 'quiz_editor_view.dart';

class TeacherQuizzesView extends ConsumerWidget {
  const TeacherQuizzesView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quizzesAsync = ref.watch(teacherQuizzesProvider);
    final tokens = context.pixel;

    return Scaffold(
      body: quizzesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => PixelStateBanner(
          icon: const PixelSpriteIcon(PixelSprite.cross, size: 40),
          title: 'Quest Load Failed',
          message: '$err',
          action: PixelButton(
            label: 'Retry',
            onPressed: () => ref.invalidate(teacherQuizzesProvider),
          ),
        ),
        data: (quizzes) {
          Future<void> openForge() async {
            final router = GoRouter.maybeOf(context);
            if (router != null) {
              await router.push('/ai-forge');
            } else {
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AiStudyForgeView()),
              );
            }
            ref.invalidate(teacherQuizzesProvider);
          }

          if (quizzes.isEmpty) {
            return PixelStateBanner(
              icon: const PixelSpriteIcon(PixelSprite.scroll, size: 52),
              title: 'No Quests Forged Yet',
              message:
                  'Create your first quiz manually or forge one from your notes with AI Study Forge.',
              action: PixelButton(
                key: const Key('teacher_ai_forge_button'),
                label: 'AI Study Forge',
                variant: PixelButtonVariant.gold,
                icon: const PixelSpriteIcon(PixelSprite.spark, size: 18),
                onPressed: openForge,
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(teacherQuizzesProvider),
            child: PixelResponsiveContainer(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final cols = pixelGridColumns(
                    constraints.maxWidth,
                    wideCols: 2,
                    mediumCols: 2,
                  );
                  const gutter = 16.0;
                  final cardWidth = (constraints.maxWidth - gutter * (cols - 1)) / cols;

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 72),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PixelPanel(
                          color: tokens.surfaceAlt,
                          padding: const EdgeInsets.all(14),
                          child: Wrap(
                            spacing: 12,
                            runSpacing: 10,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const PixelSpriteIcon(PixelSprite.spark, size: 22),
                                  const SizedBox(width: 10),
                                  Flexible(
                                    child: Text(
                                      'Turn lecture notes, PDFs, or NotebookLM into quizzes & Study Tomes.',
                                      style: PixelTheme.bodyStyle(
                                        13,
                                        color: tokens.ink,
                                        weight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              PixelButton(
                                key: const Key('teacher_ai_forge_button'),
                                label: 'AI Study Forge',
                                compact: true,
                                variant: PixelButtonVariant.gold,
                                icon: const PixelSpriteIcon(PixelSprite.tome, size: 16),
                                onPressed: openForge,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: gutter,
                          runSpacing: gutter,
                          children: [
                            for (final quiz in quizzes)
                              SizedBox(
                                width: cols == 1 ? constraints.maxWidth : cardWidth,
                                child: _TeacherQuizCard(quiz: quiz),
                              ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final router = GoRouter.maybeOf(context);
          if (router != null) {
            await router.push('/teacher/quiz/new');
          } else {
            await Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const QuizEditorView()),
            );
          }
          ref.invalidate(teacherQuizzesProvider);
        },
        backgroundColor: tokens.primary,
        foregroundColor: tokens.onPrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: BorderSide(color: tokens.border, width: 2),
        ),
        icon: const Icon(Icons.add),
        label: Text(
          'New Quiz',
          style: PixelTheme.displayStyle(13, color: tokens.onPrimary),
        ),
      ),
    );
  }
}

class _TeacherQuizCard extends ConsumerWidget {
  const _TeacherQuizCard({required this.quiz});

  final Quiz quiz;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.pixel;
    return PixelPanel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  quiz.title,
                  style: PixelTheme.displayStyle(15, color: tokens.ink),
                ),
              ),
              const SizedBox(width: 8),
              PixelBadge(
                compact: true,
                color: quiz.isPublished ? tokens.success : tokens.gold,
                textColor: quiz.isPublished ? Colors.white : tokens.onGold,
                label: quiz.isPublished ? 'Published' : 'Draft',
              ),
              PopupMenuButton<String>(
                tooltip: 'More actions',
                onSelected: (value) {
                  if (value == 'delete') _confirmDelete(context, ref);
                },
                itemBuilder: (ctx) => [
                  PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(Icons.delete_outline, size: 18, color: tokens.danger),
                        const SizedBox(width: 8),
                        Text(
                          'Delete Quiz',
                          style: PixelTheme.bodyStyle(13, color: tokens.danger, weight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (quiz.description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(quiz.description, style: PixelTheme.bodyStyle(13, color: tokens.mutedInk)),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PixelBadge(
                compact: true,
                color: tokens.surfaceAlt,
                textColor: tokens.ink,
                label: quiz.category,
              ),
              PixelBadge(
                compact: true,
                color: tokens.surfaceAlt,
                textColor: tokens.ink,
                label: questionCountLabel(quiz.questionCount),
              ),
              PixelBadge(
                compact: true,
                color: tokens.surfaceAlt,
                textColor: tokens.ink,
                leading: const PixelSpriteIcon(PixelSprite.hourglass, size: 14),
                label: formatMinutes(quiz.timeLimitSec),
              ),
              PixelBadge(
                compact: true,
                // Students cannot join a draft, so its code is not offered for sharing yet.
                color: quiz.isPublished ? tokens.gold : tokens.surfaceAlt,
                textColor: quiz.isPublished ? tokens.onGold : tokens.mutedInk,
                leading: const PixelSpriteIcon(PixelSprite.key, size: 14),
                trailing:
                    quiz.isPublished ? Icon(Icons.copy, size: 13, color: tokens.onGold) : null,
                label: quiz.isPublished ? 'Code: ${quiz.joinCode}' : 'Code: after publishing',
                onTap: quiz.isPublished
                    ? () {
                        Clipboard.setData(ClipboardData(text: quiz.joinCode));
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Join code ${quiz.joinCode} copied!')),
                        );
                      }
                    : null,
              ),
            ],
          ),
          if (!quiz.isPublished) ...[
            const SizedBox(height: 10),
            Text(
              quiz.questionCount == 0
                  ? 'Add a question, then publish. Students can\'t join a draft.'
                  : 'Ready to publish? Students can\'t join a draft.',
              style: PixelTheme.bodyStyle(13, color: tokens.ink, weight: FontWeight.w600),
            ),
          ],
          const Divider(height: 22),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!quiz.isPublished && quiz.questionCount > 0)
                PixelButton(
                  label: 'Publish',
                  compact: true,
                  onPressed: () => publishQuiz(context, ref, quiz),
                ),
              PixelButton(
                label: 'Questions',
                compact: true,
                variant: quiz.isPublished || quiz.questionCount > 0
                    ? PixelButtonVariant.secondary
                    : PixelButtonVariant.primary,
                onPressed: () async {
                  final router = GoRouter.maybeOf(context);
                  if (router != null) {
                    await router.push('/teacher/quiz/questions', extra: quiz);
                  } else {
                    await Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => QuestionManagerView(quiz: quiz)),
                    );
                  }
                  ref.invalidate(teacherQuizzesProvider);
                },
              ),
              PixelButton(
                label: 'Edit',
                compact: true,
                variant: PixelButtonVariant.outline,
                onPressed: () async {
                  final router = GoRouter.maybeOf(context);
                  if (router != null) {
                    await router.push('/teacher/quiz/edit', extra: quiz);
                  } else {
                    await Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => QuizEditorView(existingQuiz: quiz)),
                    );
                  }
                  ref.invalidate(teacherQuizzesProvider);
                },
              ),
              if (quiz.isPublished)
                PixelButton(
                  key: Key('copy_invite_link_${quiz.id}'),
                  label: 'Copy Link',
                  compact: true,
                  variant: PixelButtonVariant.gold,
                  icon: const Icon(Icons.link, size: 15),
                  onPressed: () {
                    final url = buildQuizInviteLink(quiz.joinCode);
                    Clipboard.setData(ClipboardData(text: url));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Invite link copied! (${quiz.joinCode})')),
                    );
                  },
                ),
              PixelButton(
                label: 'Results',
                compact: true,
                variant:
                    quiz.isPublished ? PixelButtonVariant.primary : PixelButtonVariant.outline,
                onPressed: () {
                  final router = GoRouter.maybeOf(context);
                  if (router != null) {
                    router.push('/teacher/quiz/results', extra: quiz);
                  } else {
                    Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => QuizAnalyticsView(quiz: quiz)),
                    );
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Delete Quiz?',
          style: PixelTheme.displayStyle(16, color: ctx.pixel.ink, weight: FontWeight.w700),
        ),
        content: Text(
          'Delete "${quiz.title}" and all its questions?',
          style: PixelTheme.bodyStyle(14, color: ctx.pixel.ink, height: 1.45),
        ),
        actions: [
          PixelButton(
            label: 'Cancel',
            compact: true,
            variant: PixelButtonVariant.outline,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          PixelButton(
            label: 'Delete',
            compact: true,
            variant: PixelButtonVariant.danger,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(quizRepositoryProvider).deleteQuiz(quiz.id);
      ref.invalidate(teacherQuizzesProvider);
    }
  }
}
