import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/question.dart';
import '../../models/quiz.dart';
import '../../providers/quiz_providers.dart';
import '../../services/quiz_authoring_service.dart';
import '../../theme/pixel_theme.dart';
import '../../widgets/pixel/pixel_badge.dart';
import '../../widgets/pixel/pixel_panel.dart';
import '../../widgets/pixel/pixel_progress_bar.dart';
import '../../widgets/pixel/pixel_responsive.dart';
import '../../widgets/pixel/pixel_sprites.dart';

class QuizAnalyticsView extends ConsumerWidget {
  const QuizAnalyticsView({super.key, required this.quiz});

  final Quiz quiz;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final attemptsAsync = ref.watch(quizAttemptsProvider(quiz.id));
    final questionsAsync = ref.watch(quizQuestionsProvider(quiz.id));
    final tokens = context.pixel;

    return Scaffold(
      appBar: AppBar(
        title: Text('Results · ${quiz.title}'),
        actions: [
          IconButton(
            tooltip: 'Copy CSV grades',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: const Icon(Icons.copy_all),
            onPressed: () {
              final attempts = attemptsAsync.valueOrNull ?? const <QuizAttemptRecord>[];
              if (attempts.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('No submissions to export yet.')),
                );
                return;
              }
              final csv = QuizAuthoringService.exportAttemptsCsv(quiz, attempts);
              Clipboard.setData(ClipboardData(text: csv));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('CSV gradebook copied to clipboard!')),
              );
            },
          ),
        ],
      ),
      body: attemptsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => PixelStateBanner(
          icon: const PixelSpriteIcon(PixelSprite.cross, size: 40),
          title: 'Analytics Unavailable',
          message: '$e',
        ),
        data: (attempts) {
          final questions = questionsAsync.valueOrNull ?? const <Question>[];
          if (attempts.isEmpty) {
            return PixelStateBanner(
              icon: const PixelSpriteIcon(PixelSprite.scroll, size: 48),
              title: 'No Submissions Yet',
              message: 'Share join code ${quiz.joinCode} with your students.',
            );
          }

          final avgPercent =
              attempts.map((a) => a.percent).reduce((a, b) => a + b) / attempts.length;
          final bestPercent = attempts.map((a) => a.percent).reduce((a, b) => a > b ? a : b);

          return PixelResponsiveContainer(
            maxWidth: 920,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _KpiTile(
                        label: 'Submissions',
                        value: '${attempts.length}',
                        sprite: PixelSprite.studentAvatarHead,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _KpiTile(
                        label: 'Avg Score',
                        value: '${avgPercent.toStringAsFixed(0)}%',
                        sprite: PixelSprite.compass,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _KpiTile(
                        label: 'Best',
                        value: '${bestPercent.toStringAsFixed(0)}%',
                        sprite: PixelSprite.trophy,
                      ),
                    ),
                  ],
                ),
                if (questions.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  Text(
                    'Question Accuracy Breakdown',
                    style: PixelTheme.displayStyle(15, color: tokens.ink),
                  ),
                  const SizedBox(height: 10),
                  for (var i = 0; i < questions.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _QuestionAccuracyRow(
                        index: i,
                        question: questions[i],
                        attempts: attempts,
                      ),
                    ),
                ],
                const SizedBox(height: 20),
                Text(
                  'Student Submissions',
                  style: PixelTheme.displayStyle(15, color: tokens.ink),
                ),
                const SizedBox(height: 10),
                for (final a in attempts)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: PixelPanel(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: tokens.surfaceAlt,
                              border: Border.all(color: tokens.border, width: 2),
                            ),
                            child: const PixelSpriteIcon(PixelSprite.studentAvatarHead, size: 22),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  a.studentName,
                                  style: PixelTheme.bodyStyle(
                                    15,
                                    color: tokens.ink,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '${a.correct}/${a.total} correct · ${a.skipped} skipped',
                                  style: PixelTheme.bodyStyle(12, color: tokens.mutedInk),
                                ),
                              ],
                            ),
                          ),
                          PixelBadge(
                            compact: true,
                            color: a.percent >= 70 ? tokens.success : tokens.gold,
                            textColor: a.percent >= 70 ? Colors.white : tokens.onGold,
                            label: '${a.percent.toStringAsFixed(0)}%',
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.label,
    required this.value,
    required this.sprite,
  });

  final String label;
  final String value;
  final PixelSprite sprite;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    return PixelPanel(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          PixelSpriteIcon(sprite, size: 24),
          const SizedBox(height: 8),
          Text(value, style: PixelTheme.displayStyle(18, color: tokens.ink)),
          const SizedBox(height: 2),
          Text(label, style: PixelTheme.bodyStyle(11, color: tokens.mutedInk)),
        ],
      ),
    );
  }
}

class _QuestionAccuracyRow extends StatelessWidget {
  const _QuestionAccuracyRow({
    required this.index,
    required this.question,
    required this.attempts,
  });

  final int index;
  final Question question;
  final List<QuizAttemptRecord> attempts;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    int correctCount = 0;
    for (final a in attempts) {
      if (index < a.answers.length && a.answers[index] == question.correctIndex) {
        correctCount++;
      }
    }
    final ratio = attempts.isEmpty ? 0.0 : correctCount / attempts.length;
    return PixelPanel(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Q${index + 1}: ${question.text}',
            style: PixelTheme.bodyStyle(14, color: tokens.ink, weight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: PixelProgressBar(
                  value: ratio,
                  fillColor: ratio >= 0.7 ? tokens.success : tokens.flame,
                  height: 14,
                  segments: 10,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${(ratio * 100).toStringAsFixed(0)}%',
                style: PixelTheme.displayStyle(12, color: tokens.ink),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
