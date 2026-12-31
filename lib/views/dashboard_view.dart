import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth_provider.dart';
import '../providers/profile_provider.dart';
import '../providers/quiz_providers.dart';
import '../providers/repository_providers.dart';
import '../providers/selected_category_provider.dart';
import '../services/gamification_service.dart';
import '../theme/pixel_theme.dart';
import '../widgets/pixel/pixel_badge.dart';
import '../widgets/pixel/pixel_button.dart';
import '../widgets/pixel/pixel_panel.dart';
import '../widgets/pixel/pixel_progress_bar.dart';
import '../widgets/pixel/pixel_responsive.dart';
import '../widgets/pixel/pixel_sprites.dart';
import '../widgets/pixel/pixel_text_field.dart';
import 'ai/ai_study_forge_view.dart';
import 'daily/daily_quest_view.dart';
import 'game_night/game_night_hub_view.dart';

/// --- VIEW 1: STUDENT RPG QUEST BOARD ---
/// Above-the-fold layout placing Hero XP + Start Quiz side-by-side with
/// Join a Teacher Quiz on wide viewports and stacked cleanly on mobile.
class DashboardView extends ConsumerStatefulWidget {
  final VoidCallback onStartQuiz;

  const DashboardView({super.key, required this.onStartQuiz});

  @override
  ConsumerState<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends ConsumerState<DashboardView> {
  final _joinCodeController = TextEditingController();
  bool _joining = false;
  String? _joinError;

  @override
  void dispose() {
    _joinCodeController.dispose();
    super.dispose();
  }

  Future<void> _joinByCode() async {
    final code = _joinCodeController.text.trim().toUpperCase();
    if (code.isEmpty) {
      setState(() => _joinError = 'Enter a join code (e.g. EDU101).');
      return;
    }

    setState(() {
      _joining = true;
      _joinError = null;
    });

    try {
      final bundle = await ref.read(quizRepositoryProvider).joinQuizByCode(code);
      if (!mounted) return;
      if (bundle == null) {
        setState(() => _joinError = 'No published quiz found for code "$code".');
        return;
      }
      if (bundle.questions.isEmpty) {
        setState(() => _joinError = 'This quiz has no questions yet.');
        return;
      }
      ref.read(activeCustomPracticeProvider.notifier).state = null;
      ref.read(activeStudentQuizProvider.notifier).state = bundle;
      _joinCodeController.clear();
      widget.onStartQuiz();
    } catch (e) {
      if (mounted) {
        setState(() => _joinError = 'Failed to join quiz: $e');
      }
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  void _startSoloQuiz({String? category}) {
    ref.read(activeStudentQuizProvider.notifier).state = null;
    ref.read(activeCustomPracticeProvider.notifier).state = null;
    ref.read(selectedCategoryProvider.notifier).state = category;
    widget.onStartQuiz();
  }

  void _openAiStudyForge() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AiStudyForgeView(
          onStartSoloPractice: widget.onStartQuiz,
        ),
      ),
    );
  }

  void _openDailyQuest() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const DailyQuestView(),
      ),
    );
  }

  void _openGameNight() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const GameNightHubView(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(profileProvider);
    final authUser = ref.watch(authProvider).user;
    final displayName = authUser?.displayName ?? profile.name;
    final questionRepo = ref.watch(questionRepositoryProvider);
    final categories = questionRepo.getCategories();
    final tokens = context.pixel;
    final level = GamificationService.levelForXp(profile.xp);
    final levelProgress = GamificationService.levelProgress(profile.xp);

    return PixelResponsiveContainer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 780;
          final cols = pixelGridColumns(constraints.maxWidth);
          const gutter = 16.0;
          final tileWidth = (constraints.maxWidth - gutter * (cols - 1)) / cols;

          final heroCard = PixelPanel(
            color: tokens.surface,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: tokens.surfaceAlt,
                        border: Border.all(color: tokens.border, width: 2),
                      ),
                      child: const PixelSpriteIcon(PixelSprite.studentAvatar, size: 36),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Welcome back, $displayName!',
                            style: PixelTheme.displayStyle(18, color: tokens.primary),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Join a teacher quest or train solo to level up.',
                            style: PixelTheme.bodyStyle(13, color: tokens.mutedInk),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    PixelBadge(
                      compact: true,
                      color: tokens.gold,
                      textColor: tokens.onGold,
                      leading: const PixelSpriteIcon(PixelSprite.coin, size: 16),
                      label: '${profile.xp} XP',
                    ),
                    const SizedBox(width: 8),
                    PixelBadge(
                      compact: true,
                      color: tokens.surfaceAlt,
                      textColor: tokens.ink,
                      label: 'Lv.$level',
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                PixelProgressBar(value: levelProgress, fillColor: tokens.primary),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    PixelButton(
                      label: 'Start Quiz',
                      icon: const PixelSpriteIcon(PixelSprite.scroll, size: 18),
                      expand: !isWide,
                      onPressed: () => _startSoloQuiz(),
                    ),
                    PixelButton(
                      key: const Key('student_daily_quest_button'),
                      label: 'Daily Quest',
                      variant: PixelButtonVariant.gold,
                      icon: const PixelSpriteIcon(PixelSprite.crown, size: 18),
                      expand: !isWide,
                      onPressed: _openDailyQuest,
                    ),
                    PixelButton(
                      key: const Key('student_game_night_button'),
                      label: 'Game Night',
                      variant: PixelButtonVariant.secondary,
                      icon: const PixelSpriteIcon(PixelSprite.trophy, size: 18),
                      expand: !isWide,
                      onPressed: _openGameNight,
                    ),
                    PixelButton(
                      key: const Key('student_ai_forge_button'),
                      label: 'AI Study Forge',
                      variant: PixelButtonVariant.outline,
                      icon: const PixelSpriteIcon(PixelSprite.spark, size: 18),
                      expand: !isWide,
                      onPressed: _openAiStudyForge,
                    ),
                    Text(
                      '10 random questions across all topics',
                      style: PixelTheme.bodyStyle(12, color: tokens.mutedInk),
                    ),
                  ],
                ),
              ],
            ),
          );

          final joinCard = PixelPanel(
            color: tokens.surfaceAlt,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const PixelSpriteIcon(PixelSprite.key, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Join a Teacher Quiz',
                        style: PixelTheme.displayStyle(15, color: tokens.ink),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Enter the 6-character quest code from your teacher.',
                  style: PixelTheme.bodyStyle(13, color: tokens.mutedInk),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: PixelTextField(
                        controller: _joinCodeController,
                        textCapitalization: TextCapitalization.characters,
                        hintText: 'Code (e.g. EDU101)',
                        isDense: true,
                        // Join codes are always 6 letters and digits.
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                          LengthLimitingTextInputFormatter(6),
                        ],
                        onChanged: (_) {
                          if (_joinError != null) setState(() => _joinError = null);
                        },
                        onSubmitted: (_) => _joinByCode(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    PixelButton(
                      label: 'Join',
                      variant: PixelButtonVariant.gold,
                      isLoading: _joining,
                      onPressed: _joining ? null : _joinByCode,
                    ),
                  ],
                ),
                if (_joinError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _joinError!,
                    style: PixelTheme.bodyStyle(12, color: tokens.danger, weight: FontWeight.w600),
                  ),
                ],
              ],
            ),
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isWide)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 7, child: heroCard),
                      const SizedBox(width: 16),
                      Expanded(flex: 5, child: joinCard),
                    ],
                  ),
                )
              else ...[
                heroCard,
                const SizedBox(height: 12),
                joinCard,
              ],
              const SizedBox(height: 24),
              Text(
                'Quiz by Category',
                style: PixelTheme.displayStyle(16, color: tokens.ink),
              ),
              const SizedBox(height: 12),
              if (categories.isEmpty)
                PixelStateBanner(
                  icon: const PixelSpriteIcon(PixelSprite.scroll, size: 40),
                  title: 'No Solo Quests Yet',
                  message: 'No questions loaded in the local practice bank.',
                )
              else
                Wrap(
                  spacing: gutter,
                  runSpacing: gutter,
                  children: [
                    for (final category in categories)
                      SizedBox(
                        width: cols == 1 ? constraints.maxWidth : tileWidth,
                        child: _CategoryQuestCard(
                          title: category,
                          subtitle: '${questionRepo.getByCategory(category).length} questions',
                          sprite: _spriteForCategory(category),
                          onTap: () => _startSoloQuiz(category: category),
                        ),
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }

  PixelSprite _spriteForCategory(String category) {
    switch (category) {
      case 'Technology':
        return PixelSprite.device;
      case 'Computing Basics':
        return PixelSprite.chip;
      case 'Science':
        return PixelSprite.flask;
      case 'Mathematics':
        return PixelSprite.abacus;
      case 'General Knowledge':
        return PixelSprite.globe;
      default:
        return PixelSprite.scroll;
    }
  }
}

class _CategoryQuestCard extends StatelessWidget {
  const _CategoryQuestCard({
    required this.title,
    required this.subtitle,
    required this.sprite,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final PixelSprite sprite;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    return PixelPanel(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: tokens.surfaceAlt,
              border: Border.all(color: tokens.border, width: 2),
            ),
            child: PixelSpriteIcon(sprite, size: 28),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: PixelTheme.displayStyle(13, color: tokens.ink),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: PixelTheme.bodyStyle(12, color: tokens.mutedInk),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: tokens.ink),
        ],
      ),
    );
  }
}
