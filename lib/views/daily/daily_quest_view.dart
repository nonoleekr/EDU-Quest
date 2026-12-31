import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/daily_quest.dart';
import '../../providers/auth_provider.dart';
import '../../providers/daily_quest_providers.dart';
import '../../services/chiptune_sfx_service.dart';
import '../../services/daily_quest_service.dart';
import '../../theme/pixel_theme.dart';
import '../../widgets/navigation_shell.dart';
import '../../widgets/pixel/pixel_badge.dart';
import '../../widgets/pixel/pixel_button.dart';
import '../../widgets/pixel/pixel_panel.dart';
import '../../widgets/pixel/pixel_progress_bar.dart';
import '../../widgets/pixel/pixel_responsive.dart';
import '../../widgets/pixel/pixel_sprites.dart';

/// 16-bit Pixel RPG Wordle-style Daily Quest (5 escalating stages,
/// Asia/Kuala_Lumpur calendar day, zero-signup guest play, spoiler-free share card).
class DailyQuestView extends ConsumerStatefulWidget {
  const DailyQuestView({super.key});

  @override
  ConsumerState<DailyQuestView> createState() => _DailyQuestViewState();
}

class _DailyQuestViewState extends ConsumerState<DailyQuestView> {
  DailyQuest? _quest;
  DailyQuestResult? _result;
  int _stageIndex = 0;
  final List<int?> _selectedAnswers = [];
  final List<int> _perQuestionMs = [];
  final List<DailyTile?> _liveTiles = [];
  int _runningScore = 0;
  int _lastStagePoints = 0;
  bool _stageLocked = false;
  bool _submitting = false;
  String? _submitError;

  int _secondsLeft = 20;
  int _elapsedQuestionMs = 0;
  Timer? _questionTimer;
  Timer? _countdownTimer;
  Duration _untilNextQuest = Duration.zero;

  @override
  void initState() {
    super.initState();
    _refreshNextCountdown();
    _countdownTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) {
        if (mounted) setState(_refreshNextCountdown);
      },
    );
  }

  @override
  void dispose() {
    _questionTimer?.cancel();
    _countdownTimer?.cancel();
    super.dispose();
  }

  void _refreshNextCountdown() {
    final now = ref.read(dailyQuestNowProvider)();
    _untilNextQuest = DailyQuestService.timeUntilNextQuestMyt(now);
  }

  void _initQuestSession(DailyQuest quest, DailyQuestResult? existing) {
    if (_quest?.questDate == quest.questDate) return;
    _quest = quest;
    _result = existing;
    _stageIndex = 0;
    _selectedAnswers
      ..clear()
      ..addAll(List<int?>.filled(quest.questions.length, null));
    _perQuestionMs
      ..clear()
      ..addAll(List<int>.filled(quest.questions.length, 0));
    _liveTiles
      ..clear()
      ..addAll(List<DailyTile?>.filled(quest.questions.length, null));
    _runningScore = 0;
    _lastStagePoints = 0;
    _stageLocked = false;
    _submitError = null;

    if (existing == null && quest.questions.isNotEmpty) {
      _startStageTimer(quest.questions.first.timeLimitSec);
    }
  }

  void _startStageTimer(int timeLimitSec) {
    _questionTimer?.cancel();
    _secondsLeft = timeLimitSec;
    _elapsedQuestionMs = 0;
    _questionTimer = Timer.periodic(const Duration(milliseconds: 250), (timer) {
      if (!mounted || _stageLocked || _result != null) {
        timer.cancel();
        return;
      }
      final nextElapsed = _elapsedQuestionMs + 250;
      final limitMs = timeLimitSec * 1000;
      if (nextElapsed >= limitMs) {
        timer.cancel();
        setState(() {
          _elapsedQuestionMs = limitMs;
          _secondsLeft = 0;
        });
        _lockAnswer(null);
      } else {
        setState(() {
          _elapsedQuestionMs = nextElapsed;
          _secondsLeft = ((limitMs - nextElapsed) / 1000).ceil();
        });
      }
    });
  }

  void _lockAnswer(int? optionIndex) {
    final quest = _quest;
    if (quest == null || _stageLocked || _result != null) return;
    _questionTimer?.cancel();

    final dq = quest.questions[_stageIndex];
    final qMs = _elapsedQuestionMs.clamp(0, dq.timeLimitSec * 1000);
    _selectedAnswers[_stageIndex] = optionIndex;
    _perQuestionMs[_stageIndex] = qMs;

    HapticFeedback.lightImpact();

    if (quest.isCloud) {
      // Cloud mode hides correct_index until final server RPC submission.
      ref.read(sfxServiceProvider).play(PixelSfx.tap);
      setState(() {
        _stageLocked = true;
        _lastStagePoints = 0;
        _liveTiles[_stageIndex] = optionIndex == null ? DailyTile.skipped : null;
      });
      return;
    }

    final isCorrect = optionIndex != null && dq.question.isCorrect(optionIndex);
    final outcome = DailyQuestService.scoreAnswer(
      isCorrect: isCorrect,
      isSkipped: optionIndex == null,
      elapsedMs: qMs,
      stage: dq.stage,
      timeLimitSecOverride: dq.timeLimitSec,
      multiplierOverride: dq.multiplier,
    );

    ref.read(sfxServiceProvider).play(
          outcome.isCorrect ? PixelSfx.correct : PixelSfx.wrong,
        );

    setState(() {
      _stageLocked = true;
      _liveTiles[_stageIndex] = outcome.tile;
      _lastStagePoints = outcome.points;
      _runningScore += outcome.points;
    });
  }

  Future<void> _nextStageOrFinish() async {
    final quest = _quest;
    if (quest == null) return;

    if (_stageIndex < quest.questions.length - 1) {
      setState(() {
        _stageIndex += 1;
        _stageLocked = false;
        _lastStagePoints = 0;
      });
      _startStageTimer(quest.questions[_stageIndex].timeLimitSec);
      return;
    }

    setState(() {
      _submitting = true;
      _submitError = null;
    });

    try {
      final saved = await ref.read(dailyQuestRepositoryProvider).submitAttempt(
            quest: quest,
            selectedIndexes: List<int?>.from(_selectedAnswers),
            perQuestionMs: List<int>.from(_perQuestionMs),
          );
      ref.invalidate(todayDailyQuestProvider);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      ref.read(sfxServiceProvider).play(PixelSfx.victory);
      setState(() {
        _result = saved;
        _submitting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitError = 'Could not save your Daily Quest result: $e';
      });
    }
  }

  void _copyShareCard(DailyQuestResult result) {
    final text = DailyQuestService.buildShareText(result);
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Daily Quest share grid copied to clipboard!')),
    );
  }

  void _leaveDaily() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }
    final user = ref.read(authProvider).user;
    if (user == null) {
      context.go('/auth');
    } else if (user.isTeacher) {
      context.go('/teacher');
    } else {
      context.go('/student');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    final questAsync = ref.watch(todayDailyQuestProvider);
    final discordCtx = ref.watch(discordActivityContextProvider);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: const Icon(Icons.arrow_back),
          onPressed: _leaveDaily,
        ),
        title: Row(
          children: [
            const PixelSpriteIcon(PixelSprite.crown, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Daily Quest',
                overflow: TextOverflow.ellipsis,
                style: PixelTheme.displayStyle(16, color: tokens.onPrimary),
              ),
            ),
          ],
        ),
        actions: const [PixelHudActions()],
      ),
      body: questAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => PixelStateBanner(
          icon: const PixelSpriteIcon(PixelSprite.cross, size: 42),
          title: 'Daily Quest Unavailable',
          message: '$err',
          action: PixelButton(
            label: 'Retry',
            onPressed: () => ref.invalidate(todayDailyQuestProvider),
          ),
        ),
        data: (bundle) {
          _initQuestSession(bundle.quest, bundle.existingResult);
          final quest = _quest!;

          if (quest.questions.isEmpty) {
            return PixelStateBanner(
              icon: const PixelSpriteIcon(PixelSprite.scroll, size: 44),
              title: 'No Questions Loaded',
              message: 'Add questions to the practice bank to launch Daily Quest.',
              action: PixelButton(label: 'Back', onPressed: _leaveDaily),
            );
          }

          if (_submitting) {
            return const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('Scoring Daily Quest...'),
                ],
              ),
            );
          }

          final result = _result;
          if (result != null) {
            return _buildCompletedView(tokens, quest, result, discordCtx.isEmbedded);
          }

          return _buildActiveStageView(tokens, quest, discordCtx.isEmbedded);
        },
      ),
    );
  }

  Widget _buildActiveStageView(
    PixelThemeTokens tokens,
    DailyQuest quest,
    bool inDiscord,
  ) {
    final dq = quest.questions[_stageIndex];
    final selected = _selectedAnswers[_stageIndex];
    final isBoss = dq.multiplier > 1;
    final lowOnTime = _secondsLeft <= 5 && !_stageLocked;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final stats = ref.read(dailyQuestRepositoryProvider).getStats();

    return PixelResponsiveContainer(
      maxWidth: 760,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PixelPanel(
            color: tokens.surface,
            shadowOffset: const Offset(2, 2),
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      quest.title,
                      key: const Key('daily_quest_title'),
                      style: PixelTheme.displayStyle(15, color: tokens.primary),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        PixelBadge(
                          compact: true,
                          color: tokens.surfaceAlt,
                          textColor: tokens.ink,
                          label: '${quest.questDate} MYT',
                        ),
                        if (stats.currentStreak > 0)
                          PixelBadge(
                            compact: true,
                            color: tokens.gold,
                            textColor: tokens.onGold,
                            leading: const PixelSpriteIcon(PixelSprite.flame, size: 14),
                            label: '${stats.currentStreak}d',
                          ),
                        if (inDiscord)
                          PixelBadge(
                            compact: true,
                            color: tokens.primary,
                            textColor: tokens.onPrimary,
                            label: 'Discord Activity',
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _DailyTileStrip(
                  total: quest.questions.length,
                  currentIndex: _stageIndex,
                  tiles: _liveTiles,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              PixelBadge(
                key: const Key('daily_stage_badge'),
                compact: true,
                color: isBoss ? tokens.flame : tokens.gold,
                textColor: isBoss ? Colors.white : tokens.onGold,
                leading: PixelSpriteIcon(
                  isBoss ? PixelSprite.crown : PixelSprite.spark,
                  size: 14,
                ),
                label: 'Stage ${_stageIndex + 1}/${quest.questions.length} · ${dq.stage.label}',
              ),
              const Spacer(),
              AnimatedOpacity(
                duration:
                    disableAnimations ? Duration.zero : const Duration(milliseconds: 200),
                opacity: lowOnTime && !disableAnimations && _secondsLeft.isOdd ? 0.65 : 1.0,
                child: PixelBadge(
                  compact: true,
                  color: lowOnTime
                      ? tokens.danger.withValues(alpha: 0.16)
                      : tokens.surfaceAlt,
                  textColor: lowOnTime ? tokens.danger : tokens.ink,
                  leading: const PixelSpriteIcon(PixelSprite.hourglass, size: 14),
                  label: '${_secondsLeft}s',
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          PixelProgressBar(
            value: _secondsLeft / dq.timeLimitSec,
            fillColor: lowOnTime ? tokens.danger : (isBoss ? tokens.flame : tokens.primary),
            segments: dq.timeLimitSec.clamp(4, 20),
          ),
          const SizedBox(height: 14),
          PixelPanel(
            color: tokens.surface,
            borderColor: isBoss ? tokens.flame : tokens.border,
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dq.question.category.toUpperCase(),
                  style: PixelTheme.displayStyle(10, color: tokens.mutedInk),
                ),
                const SizedBox(height: 6),
                Text(
                  dq.question.text,
                  style: PixelTheme.bodyStyle(
                    17,
                    color: tokens.ink,
                    weight: FontWeight.w700,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          for (var idx = 0; idx < dq.question.options.length; idx++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _buildOptionTile(tokens, dq, idx, selected),
            ),
          if (_submitError != null) ...[
            PixelPanel(
              color: tokens.danger.withValues(alpha: 0.12),
              borderColor: tokens.danger,
              shadowOffset: Offset.zero,
              padding: const EdgeInsets.all(12),
              child: Text(
                _submitError!,
                style: PixelTheme.bodyStyle(13, color: tokens.danger, weight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (_stageLocked) ...[
            if (!quest.isCloud)
              PixelPanel(
                color: tokens.surfaceAlt,
                shadowOffset: const Offset(2, 2),
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          _lastStagePoints > 0
                              ? (isBoss
                                  ? 'BOSS 2X! +$_lastStagePoints PTS'
                                  : '+$_lastStagePoints PTS')
                              : (selected == null ? 'TIME UP · 0 PTS' : 'NOT QUITE · 0 PTS'),
                          style: PixelTheme.displayStyle(
                            12,
                            color: _lastStagePoints > 0 ? tokens.success : tokens.danger,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          'Total: $_runningScore',
                          style: PixelTheme.displayStyle(11, color: tokens.ink),
                        ),
                      ],
                    ),
                    if (dq.question.explanation.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        dq.question.explanation,
                        style: PixelTheme.bodyStyle(13, color: tokens.ink, height: 1.4),
                      ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 12),
            PixelButton(
              key: const Key('daily_next_button'),
              label: _stageIndex == quest.questions.length - 1
                  ? 'Finish Daily Quest'
                  : 'Next Stage',
              variant: PixelButtonVariant.gold,
              expand: true,
              onPressed: _nextStageOrFinish,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOptionTile(
    PixelThemeTokens tokens,
    DailyQuestQuestion dq,
    int idx,
    int? selected,
  ) {
    final letter = String.fromCharCode(65 + idx);
    final optionText = dq.question.options[idx];
    final isCloud = _quest?.isCloud ?? false;

    var borderColor = tokens.border;
    var bgColor = tokens.surface;
    Widget? trailing;

    if (_stageLocked && !isCloud) {
      if (idx == dq.question.correctIndex) {
        borderColor = tokens.success;
        bgColor = tokens.success.withValues(alpha: 0.16);
        trailing = const PixelSpriteIcon(PixelSprite.check, size: 18);
      } else if (selected == idx) {
        borderColor = tokens.danger;
        bgColor = tokens.danger.withValues(alpha: 0.16);
        trailing = const PixelSpriteIcon(PixelSprite.cross, size: 18);
      }
    } else if (selected == idx) {
      borderColor = tokens.primary;
      bgColor = tokens.primary.withValues(alpha: 0.14);
    }

    return Semantics(
      button: true,
      enabled: !_stageLocked,
      child: PixelPanel(
        key: Key('daily_option_$idx'),
        onTap: _stageLocked ? null : () => _lockAnswer(idx),
        color: bgColor,
        borderColor: borderColor,
        shadowOffset: selected == idx ? const Offset(2, 2) : const Offset(4, 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 32),
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected == idx ? tokens.primary : tokens.surfaceAlt,
                  border: Border.all(color: tokens.border, width: 2),
                ),
                child: Text(
                  letter,
                  style: PixelTheme.displayStyle(
                    12,
                    color: selected == idx ? tokens.onPrimary : tokens.ink,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  optionText,
                  style: PixelTheme.bodyStyle(
                    15,
                    color: tokens.ink,
                    weight: selected == idx ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing,
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompletedView(
    PixelThemeTokens tokens,
    DailyQuest quest,
    DailyQuestResult result,
    bool inDiscord,
  ) {
    final stats = ref.read(dailyQuestRepositoryProvider).getStats();
    final countdown = DailyQuestService.formatCountdown(_untilNextQuest);

    return PixelResponsiveContainer(
      maxWidth: 680,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PixelPanel(
            key: const Key('daily_result_panel'),
            color: tokens.surface,
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                PixelSpriteIcon(
                  result.correct >= 4 ? PixelSprite.trophy : PixelSprite.crown,
                  size: 60,
                ),
                const SizedBox(height: 12),
                Text(
                  'Daily Quest #${result.questNumber} Complete!',
                  textAlign: TextAlign.center,
                  style: PixelTheme.displayStyle(20, color: tokens.primary),
                ),
                const SizedBox(height: 6),
                Text(
                  '${result.correct} / ${result.total} correct · ${result.score} pts',
                  textAlign: TextAlign.center,
                  style: PixelTheme.bodyStyle(16, color: tokens.ink, weight: FontWeight.w700),
                ),
                const SizedBox(height: 16),
                _DailyTileStrip(
                  total: result.tiles.length,
                  currentIndex: -1,
                  tiles: result.tiles,
                  large: true,
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    PixelBadge(
                      color: tokens.gold,
                      textColor: tokens.onGold,
                      leading: const PixelSpriteIcon(PixelSprite.flame, size: 16),
                      label:
                          'Streak: ${result.streakAfter} ${result.streakAfter == 1 ? 'Day' : 'Days'}',
                    ),
                    if (stats.bestStreak > 0)
                      PixelBadge(
                        color: tokens.surfaceAlt,
                        textColor: tokens.ink,
                        label: 'Best: ${stats.bestStreak}d',
                      ),
                    if (inDiscord)
                      PixelBadge(
                        color: tokens.primary,
                        textColor: tokens.onPrimary,
                        label: 'Discord Ready',
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                PixelPanel(
                  color: tokens.surfaceAlt,
                  shadowOffset: Offset.zero,
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      Text(
                        'NEXT DAILY QUEST IN',
                        style: PixelTheme.displayStyle(10, color: tokens.mutedInk),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        countdown,
                        key: const Key('daily_countdown_text'),
                        style: PixelTheme.displayStyle(18, color: tokens.ink),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Resets daily at 00:00 Asia/Kuala_Lumpur (UTC+8)',
                        textAlign: TextAlign.center,
                        style: PixelTheme.bodyStyle(12, color: tokens.mutedInk),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    PixelButton(
                      key: const Key('daily_copy_share_button'),
                      label: 'Copy Share Grid',
                      variant: PixelButtonVariant.gold,
                      icon: const PixelSpriteIcon(PixelSprite.spark, size: 18),
                      onPressed: () => _copyShareCard(result),
                    ),
                    PixelButton(
                      label: 'Back to EduQuest',
                      variant: PixelButtonVariant.outline,
                      onPressed: _leaveDaily,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          PixelPanel(
            color: tokens.surfaceAlt,
            shadowOffset: const Offset(2, 2),
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tile Legend',
                  style: PixelTheme.displayStyle(11, color: tokens.ink),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  children: [
                    _LegendItem(color: tokens.success, label: 'Fast Correct'),
                    _LegendItem(color: tokens.gold, label: 'Correct'),
                    _LegendItem(color: tokens.danger, label: 'Wrong'),
                    _LegendItem(color: tokens.mutedInk, label: 'Skipped'),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DailyTileStrip extends StatelessWidget {
  const _DailyTileStrip({
    required this.total,
    required this.currentIndex,
    required this.tiles,
    this.large = false,
  });

  final int total;
  final int currentIndex;
  final List<DailyTile?> tiles;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    final size = large ? 42.0 : 32.0;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: [
        for (var i = 0; i < total; i++)
          _buildTileBox(
            tokens: tokens,
            size: size,
            index: i,
            tile: i < tiles.length ? tiles[i] : null,
            active: i == currentIndex,
          ),
      ],
    );
  }

  Widget _buildTileBox({
    required PixelThemeTokens tokens,
    required double size,
    required int index,
    required DailyTile? tile,
    required bool active,
  }) {
    final Color fill;
    final Color fg;
    switch (tile) {
      case DailyTile.fastCorrect:
        fill = tokens.success;
        fg = Colors.white;
      case DailyTile.correct:
        fill = tokens.gold;
        fg = tokens.onGold;
      case DailyTile.wrong:
        fill = tokens.danger;
        fg = Colors.white;
      case DailyTile.skipped:
        fill = tokens.mutedInk;
        fg = tokens.surface;
      case null:
        fill = active ? tokens.primary.withValues(alpha: 0.2) : tokens.surfaceAlt;
        fg = tokens.ink;
    }

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fill,
        border: Border.all(
          color: active ? tokens.primary : tokens.border,
          width: active ? 3 : 2,
        ),
      ),
      child: Text(
        tile == null ? '${index + 1}' : (index == 4 ? '2X' : '${index + 1}'),
        style: PixelTheme.displayStyle(large ? 12 : 10, color: fg, weight: FontWeight.w700),
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: color,
            border: Border.all(color: tokens.border, width: 1.5),
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: PixelTheme.bodyStyle(12, color: tokens.ink)),
      ],
    );
  }
}
