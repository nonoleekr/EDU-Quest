import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth_provider.dart';
import '../providers/badges_provider.dart';
import '../providers/profile_provider.dart';
import '../providers/quiz_providers.dart';
import '../providers/repository_providers.dart';
import '../services/gamification_service.dart';
import '../theme/pixel_theme.dart';
import '../widgets/pixel/pixel_atmosphere.dart';
import '../widgets/pixel/pixel_badge.dart';
import '../widgets/pixel/pixel_button.dart';
import '../widgets/pixel/pixel_panel.dart';
import '../widgets/pixel/pixel_progress_bar.dart';
import '../widgets/pixel/pixel_responsive.dart';
import '../widgets/pixel/pixel_sprites.dart';

/// --- VIEW 4: CHARACTER SHEET PROFILE & BADGE CASE ---
class ProfileView extends ConsumerWidget {
  const ProfileView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider);
    final authUser = ref.watch(authProvider).user;
    final displayName = authUser?.displayName ?? profile.name;
    final isTeacher = authUser?.isTeacher ?? false;
    final roleLabel = authUser == null
        ? 'EduQuest Learner'
        : authUser.isGuest
            ? 'Offline Practice'
            : 'EduQuest ${authUser.role.label}';
    final badges = ref.watch(badgesProvider);
    final level = GamificationService.levelForXp(profile.xp);
    final levelProgress = GamificationService.levelProgress(profile.xp);
    final xpIntoLevel = GamificationService.xpIntoCurrentLevel(profile.xp);
    final tokens = context.pixel;

    if (isTeacher) {
      final quizzesAsync = ref.watch(teacherQuizzesProvider);
      final quizzes = quizzesAsync.valueOrNull ?? const [];
      final publishedCount = quizzes.where((q) => q.isPublished).length;
      final totalQuestions = quizzes.fold<int>(0, (sum, q) => sum + q.questionCount);

      return PixelResponsiveContainer(
        maxWidth: 820,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PixelPanel(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: tokens.surfaceAlt,
                      border: Border.all(color: tokens.border, width: 2),
                    ),
                    child: const PixelSpriteIcon(PixelSprite.teacherAvatar, size: 56),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    displayName,
                    style: PixelTheme.displayStyle(20, color: tokens.ink),
                  ),
                  const SizedBox(height: 6),
                  PixelBadge(
                    compact: true,
                    color: tokens.gold,
                    textColor: tokens.onGold,
                    label: 'EduQuest Teacher',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _MetricTile(
                    label: 'Quizzes',
                    value: '${quizzes.length}',
                    sprite: PixelSprite.scroll,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MetricTile(
                    label: 'Published',
                    value: '$publishedCount',
                    sprite: PixelSprite.key,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MetricTile(
                    label: 'Questions',
                    value: '$totalQuestions',
                    sprite: PixelSprite.compass,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            if (authUser != null)
              Center(
                child: PixelButton(
                  label: 'Sign Out / Switch Role',
                  variant: PixelButtonVariant.outline,
                  onPressed: () => ref.read(authProvider.notifier).signOut(),
                ),
              ),
          ],
        ),
      );
    }

    final streakText = profile.streak == 1 ? '1 Day' : '${profile.streak} Days';

    return PixelResponsiveContainer(
      maxWidth: 820,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PixelPanel(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: tokens.surfaceAlt,
                    border: Border.all(color: tokens.border, width: 2),
                  ),
                  child: const PixelSpriteIcon(PixelSprite.studentAvatar, size: 56),
                ),
                const SizedBox(height: 12),
                Text(
                  displayName,
                  style: PixelTheme.displayStyle(20, color: tokens.ink),
                ),
                const SizedBox(height: 6),
                PixelBadge(
                  compact: true,
                  color: tokens.gold,
                  textColor: tokens.onGold,
                  label: '$roleLabel · Level $level',
                ),
                const SizedBox(height: 16),
                PixelProgressBar(value: levelProgress, fillColor: tokens.primary),
                const SizedBox(height: 6),
                Text(
                  '$xpIntoLevel / ${GamificationService.xpPerLevel} XP to Level ${level + 1}',
                  style: PixelTheme.displayStyle(11, color: tokens.mutedInk),
                ),
                const SizedBox(height: 14),
                PixelRankCrestCard(xp: profile.xp),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _MetricTile(
                  label: 'Daily Streak',
                  value: streakText,
                  sprite: PixelSprite.flame,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MetricTile(
                  label: 'Total XP',
                  value: '${profile.xp} XP',
                  sprite: PixelSprite.coin,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MetricTile(
                  label: 'Best Score',
                  value: '${profile.highScorePercent.toStringAsFixed(0)}%',
                  sprite: PixelSprite.trophy,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              const PixelSpriteIcon(PixelSprite.chest, size: 18),
              const SizedBox(width: 8),
              Text(
                'Achievement Crests',
                style: PixelTheme.displayStyle(15, color: tokens.ink),
              ),
            ],
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 560 ? 3 : 2;
              const gutter = 10.0;
              final tileW = (constraints.maxWidth - gutter * (cols - 1)) / cols;
              return Wrap(
                spacing: gutter,
                runSpacing: gutter,
                children: [
                  for (final status in badges)
                    SizedBox(
                      width: tileW,
                      child: _BadgeCrestTile(status: status),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          const Divider(),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.center,
            children: [
              PixelButton(
                label: 'Reset My Stats',
                variant: PixelButtonVariant.danger,
                onPressed: () => _showResetConfirmationModal(context, ref),
              ),
              if (authUser != null)
                PixelButton(
                  label: 'Sign Out / Switch Role',
                  variant: PixelButtonVariant.outline,
                  onPressed: () => ref.read(authProvider.notifier).signOut(),
                ),
            ],
          ),
        ],
      ),
    );
  }

  void _showResetConfirmationModal(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          title: Text(
            'Reset Your Stats?',
            style: PixelTheme.displayStyle(16, color: ctx.pixel.ink, weight: FontWeight.w700),
          ),
          content: Text(
            'This clears your XP, streak, and best score. Your quiz attempt history is kept.',
            style: PixelTheme.bodyStyle(14, color: ctx.pixel.ink, height: 1.45),
          ),
          actions: [
            PixelButton(
              label: 'Cancel',
              compact: true,
              variant: PixelButtonVariant.outline,
              onPressed: () => Navigator.of(ctx).pop(),
            ),
            PixelButton(
              label: 'Reset',
              compact: true,
              variant: PixelButtonVariant.danger,
              onPressed: () {
                ref.read(profileProvider.notifier).reset();
                if (!ref.read(isSupabaseConfiguredProvider)) {
                  ref.read(authProvider.notifier).syncStats(
                        xp: 0,
                        streak: 0,
                        lastActiveDate: null,
                        highScorePercent: 0,
                      );
                }
                Navigator.of(ctx).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Your stats have been reset.')),
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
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
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          PixelSpriteIcon(sprite, size: 28),
          const SizedBox(height: 6),
          Text(
            value,
            textAlign: TextAlign.center,
            style: PixelTheme.displayStyle(14, color: tokens.ink),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            style: PixelTheme.bodyStyle(11, color: tokens.mutedInk),
          ),
        ],
      ),
    );
  }
}

class _BadgeCrestTile extends StatelessWidget {
  const _BadgeCrestTile({required this.status});

  final BadgeStatus status;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    final sprite = switch (status.badge.id) {
      'first_quiz' => PixelSprite.flag,
      'perfect_score' => PixelSprite.crown,
      'streak_3' => PixelSprite.flame,
      'streak_7' => PixelSprite.flame,
      'veteran' => PixelSprite.medal,
      'explorer' => PixelSprite.compass,
      _ => PixelSprite.trophy,
    };

    return Tooltip(
      message: '${status.badge.name}\n${status.badge.description}',
      child: PixelPanel(
        color: status.unlocked ? tokens.surface : tokens.surfaceAlt,
        borderColor: status.unlocked ? tokens.gold : tokens.border,
        shadowOffset: status.unlocked ? const Offset(4, 4) : const Offset(2, 2),
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            PixelSpriteIcon(sprite, size: 32, silhouette: !status.unlocked),
            const SizedBox(height: 8),
            Text(
              status.badge.name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: PixelTheme.displayStyle(
                11,
                color: status.unlocked ? tokens.ink : tokens.mutedInk,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              status.unlocked ? 'Unlocked' : status.badge.description,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: PixelTheme.bodyStyle(
                10,
                color: status.unlocked ? tokens.success : tokens.mutedInk,
                weight: status.unlocked ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
