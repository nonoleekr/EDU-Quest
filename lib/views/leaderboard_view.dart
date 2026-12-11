import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/app_user.dart';
import '../models/leaderboard_entry.dart';
import '../providers/attempts_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/profile_provider.dart';
import '../providers/quiz_providers.dart';
import '../services/gamification_service.dart';
import '../theme/pixel_theme.dart';
import '../widgets/pixel/pixel_badge.dart';
import '../widgets/pixel/pixel_panel.dart';
import '../widgets/pixel/pixel_responsive.dart';
import '../widgets/pixel/pixel_sprites.dart';

/// --- VIEW 3: HALL OF FAME LEADERBOARD ---
/// Displays both the multi-student Global XP Leaderboard (with a Top-3 podium)
/// and the learner's personal best-attempts history.
class LeaderboardView extends ConsumerWidget {
  const LeaderboardView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final attempts = ref.watch(attemptsProvider);
    final profile = ref.watch(profileProvider);
    final isTeacher = ref.watch(authProvider).user?.isTeacher ?? false;
    final globalAsync = ref.watch(globalLeaderboardProvider);
    final tokens = context.pixel;

    final personalEntries = attempts
        .map((a) => LeaderboardEntry.fromAttempt(a, profile.name))
        .toList()
      ..sort((a, b) {
        final byCorrect = b.correct.compareTo(a.correct);
        return byCorrect != 0 ? byCorrect : b.date.compareTo(a.date);
      });
    final topPersonal = personalEntries.take(20).toList();

    final globalRankingBody = globalAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => PixelStateBanner(
        icon: const PixelSpriteIcon(PixelSprite.cross, size: 40),
        title: 'Rankings Unavailable',
        message: '$e',
      ),
      data: (students) {
        if (students.isEmpty) {
          return const PixelStateBanner(
            icon: PixelSpriteIcon(PixelSprite.trophy, size: 48),
            title: 'Hall of Fame Empty',
            message: 'Complete a quiz to claim the top rank!',
          );
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (students.length >= 3) ...[
              _TopThreePodium(students: students.take(3).toList()),
              const SizedBox(height: 16),
            ],
            for (var i = 0; i < students.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: PixelPanel(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      _RankPlate(index: i),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              students[i].displayName,
                              style: PixelTheme.bodyStyle(
                                15,
                                color: tokens.ink,
                                weight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Lv.${GamificationService.levelForXp(students[i].xp)} · ${students[i].streak}d streak',
                              style: PixelTheme.bodyStyle(
                                12,
                                color: tokens.mutedInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PixelBadge(
                        compact: true,
                        color: tokens.gold,
                        textColor: tokens.onGold,
                        leading: const PixelSpriteIcon(PixelSprite.coin, size: 14),
                        label: '${students[i].xp} XP',
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );

    if (isTeacher) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: tokens.surface,
                  border: Border(bottom: BorderSide(color: tokens.border, width: 2)),
                ),
                child: Text(
                  'Student Rankings (Global XP)',
                  style: PixelTheme.displayStyle(14, color: tokens.ink),
                ),
              ),
              Expanded(child: globalRankingBody),
            ],
          ),
        ),
      );
    }

    return DefaultTabController(
      length: 2,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: Column(
            children: [
              Container(
                decoration: BoxDecoration(
                  color: tokens.surface,
                  border: Border(bottom: BorderSide(color: tokens.border, width: 2)),
                ),
                child: const TabBar(
                  tabs: [
                    Tab(text: 'Global XP'),
                    Tab(text: 'My Attempts'),
                  ],
                ),
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    globalRankingBody,
                    Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: topPersonal.isEmpty
                          ? const PixelStateBanner(
                              icon: PixelSpriteIcon(PixelSprite.scroll, size: 48),
                              title: 'No Attempts Yet',
                              message: 'Finish a quiz to record your best runs here!',
                            )
                          : ListView.builder(
                              itemCount: topPersonal.length,
                              itemBuilder: (context, index) {
                                final entry = topPersonal[index];
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: PixelPanel(
                                    padding:
                                        const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                    child: Row(
                                      children: [
                                        _RankPlate(index: index),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '${entry.correct}/${entry.total} correct',
                                                style: PixelTheme.bodyStyle(
                                                  15,
                                                  color: tokens.ink,
                                                  weight: FontWeight.w700,
                                                ),
                                              ),
                                              Text(
                                                '${entry.category} · ${_formatDate(entry.date)}',
                                                style: PixelTheme.bodyStyle(
                                                  12,
                                                  color: tokens.mutedInk,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        PixelBadge(
                                          compact: true,
                                          color: entry.percent >= 70
                                              ? tokens.success
                                              : tokens.surfaceAlt,
                                          textColor:
                                              entry.percent >= 70 ? Colors.white : tokens.ink,
                                          label: '${entry.percent.toStringAsFixed(0)}%',
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }
}

class _TopThreePodium extends StatelessWidget {
  const _TopThreePodium({required this.students});

  final List<AppUser> students;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    // Order visually as 2nd - 1st - 3rd
    final order = [1, 0, 2];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final idx in order)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: PixelPanel(
                color: idx == 0 ? tokens.gold.withValues(alpha: 0.25) : tokens.surface,
                padding: EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: idx == 0 ? 16 : 10,
                ),
                child: Column(
                  children: [
                    PixelSpriteIcon(
                      idx == 0 ? PixelSprite.crown : PixelSprite.medal,
                      size: idx == 0 ? 28 : 22,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '#${idx + 1}',
                      style: PixelTheme.displayStyle(13, color: tokens.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      students[idx].displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: PixelTheme.bodyStyle(13, color: tokens.ink, weight: FontWeight.w700),
                    ),
                    Text(
                      '${students[idx].xp} XP',
                      style: PixelTheme.displayStyle(11, color: tokens.primary),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _RankPlate extends StatelessWidget {
  const _RankPlate({required this.index});

  final int index;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    final bg = switch (index) {
      0 => tokens.gold,
      1 => const Color(0xFFC0C7D6),
      2 => const Color(0xFFD99B66),
      _ => tokens.surfaceAlt,
    };
    final fg = index < 3 ? const Color(0xFF1E1B2E) : tokens.ink;

    return Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        border: Border.all(color: tokens.border, width: 2),
      ),
      child: Text(
        '${index + 1}',
        style: PixelTheme.displayStyle(13, color: fg),
      ),
    );
  }
}
