import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/repositories/daily_quest_repository.dart';
import '../../models/daily_quest.dart';
import '../../models/quiz.dart';
import '../../providers/auth_provider.dart';
import '../../providers/daily_quest_providers.dart';
import '../../services/chiptune_sfx_service.dart';
import '../../services/daily_quest_service.dart';
import '../../services/option_shuffle_service.dart';
import '../../theme/pixel_theme.dart';
import '../../widgets/navigation_shell.dart';
import '../../widgets/pixel/pixel_badge.dart';
import '../../widgets/pixel/pixel_button.dart';
import '../../widgets/pixel/pixel_option_tile.dart';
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
  String? _initializedSessionKey;
  String? _startedByUserId;
  DailyQuest? _quest;
  DailyQuestResult? _result;
  List<List<int>> _optionOrders = const [];
  bool _awaitingStart = false;
  bool _progressMismatch = false;
  bool? _savedProgressWasCloud;
  int _stageIndex = 0;
  DateTime? _stageStartedAt;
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

  DateTime _nowUtc() => ref.read(dailyQuestNowProvider)().toUtc();

  String _scopeId() => ref.read(dailyQuestScopeIdProvider);

  void _refreshNextCountdown() {
    final now = ref.read(dailyQuestNowProvider)();
    _untilNextQuest = DailyQuestService.timeUntilNextQuestMyt(now);
  }

  bool _questionIdsMatch(List<String> savedIds, DailyQuest quest) {
    if (savedIds.length != quest.questions.length) return false;
    for (var i = 0; i < savedIds.length; i++) {
      if (savedIds[i] != quest.questions[i].question.id) return false;
    }
    return true;
  }

  void _persistCurrentProgress() {
    final quest = _quest;
    if (quest == null || _result != null || _awaitingStart || _progressMismatch) return;
    final progress = DailyQuestProgress(
      questDate: quest.questDate,
      questNumber: quest.questNumber,
      isCloud: quest.isCloud,
      questionIds: [for (final dq in quest.questions) dq.question.id],
      currentStageIndex: _stageIndex,
      stageStartedAt: _stageStartedAt ?? _nowUtc(),
      stageLocked: _stageLocked,
      selectedAnswers: List<int?>.from(_selectedAnswers),
      perQuestionMs: List<int>.from(_perQuestionMs),
      liveTiles: List<DailyTile?>.from(_liveTiles),
      runningScore: _runningScore,
      lastStagePoints: _lastStagePoints,
    );
    ref.read(dailyQuestRepositoryProvider).saveInProgress(
          progress,
          scopeId: _scopeId(),
        );
  }

  void _initQuestSession(
    DailyQuest quest,
    DailyQuestResult? existing,
    DailyQuestProgress? savedProgress,
    String scopeId,
  ) {
    final qSignature = quest.questions.map((dq) => dq.question.id).join(',');
    final sessionKey = '$scopeId::${quest.questDate}::${quest.isCloud}::$qSignature';
    if (_initializedSessionKey == sessionKey) return;
    _initializedSessionKey = sessionKey;
    _questionTimer?.cancel();

    _quest = quest;
    _result = existing;
    _startedByUserId = ref.read(dailyQuestSignedInUserIdProvider);
    _submitError = null;
    _progressMismatch = false;
    _savedProgressWasCloud = null;
    _optionOrders = [
      for (var i = 0; i < quest.questions.length; i++)
        OptionShuffleService.buildDisplayOrder(
          quest.questions[i].question.options,
          seed: OptionShuffleService.seedFromStrings([
            quest.questDate,
            quest.questions[i].question.id,
          ]),
        ),
    ];

    if (existing != null || quest.questions.isEmpty) {
      _awaitingStart = false;
      _stageIndex = 0;
      _stageStartedAt = null;
      _stageLocked = false;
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
      return;
    }

    if (savedProgress != null && savedProgress.questDate == quest.questDate) {
      final matchesQuest = savedProgress.isCloud == quest.isCloud &&
          _questionIdsMatch(savedProgress.questionIds, quest);
      if (!matchesQuest) {
        // Never overwrite saved progress when cloud/local question sets differ.
        _progressMismatch = true;
        _savedProgressWasCloud = savedProgress.isCloud;
        _awaitingStart = false;
        _stageIndex = 0;
        _stageStartedAt = null;
        _stageLocked = false;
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
        return;
      }

      final total = quest.questions.length;
      _awaitingStart = false;
      _selectedAnswers
        ..clear()
        ..addAll([
          for (var i = 0; i < total; i++)
            i < savedProgress.selectedAnswers.length ? savedProgress.selectedAnswers[i] : null,
        ]);
      _perQuestionMs
        ..clear()
        ..addAll([
          for (var i = 0; i < total; i++)
            i < savedProgress.perQuestionMs.length ? savedProgress.perQuestionMs[i] : 0,
        ]);
      _liveTiles
        ..clear()
        ..addAll([
          for (var i = 0; i < total; i++)
            i < savedProgress.liveTiles.length ? savedProgress.liveTiles[i] : null,
        ]);
      _runningScore = savedProgress.runningScore;
      _lastStagePoints = savedProgress.lastStagePoints;

      final savedIdx = savedProgress.currentStageIndex.clamp(0, total - 1);
      if (savedProgress.stageLocked && savedIdx < total - 1) {
        // Left after locking an answer: resume cleanly on the next stage.
        _stageIndex = savedIdx + 1;
        _stageLocked = false;
        _lastStagePoints = 0;
        _stageStartedAt = _nowUtc();
        _startStageTimer(quest.questions[_stageIndex].timeLimitSec, initialElapsedMs: 0);
        _persistCurrentProgress();
        return;
      }

      _stageIndex = savedIdx;
      _stageLocked = savedProgress.stageLocked;
      _stageStartedAt = savedProgress.stageStartedAt;

      if (_stageLocked) {
        _secondsLeft = 0;
        _elapsedQuestionMs = _perQuestionMs[_stageIndex];
        return;
      }

      // Left mid-question: elapsed wall-clock time keeps running (no refund).
      final dq = quest.questions[_stageIndex];
      final limitMs = dq.timeLimitSec * 1000;
      final elapsedMs = _nowUtc().difference(savedProgress.stageStartedAt).inMilliseconds;
      if (elapsedMs >= limitMs) {
        final savedSelected = _selectedAnswers[_stageIndex];
        _elapsedQuestionMs = limitMs;
        _secondsLeft = 0;
        _perQuestionMs[_stageIndex] = limitMs;
        _stageLocked = true;
        if (quest.isCloud) {
          _liveTiles[_stageIndex] = savedSelected == null ? DailyTile.skipped : null;
          _lastStagePoints = 0;
        } else {
          final isCorrect = savedSelected != null && dq.question.isCorrect(savedSelected);
          final outcome = DailyQuestService.scoreAnswer(
            isCorrect: isCorrect,
            isSkipped: savedSelected == null,
            elapsedMs: limitMs,
            stage: dq.stage,
            timeLimitSecOverride: dq.timeLimitSec,
            multiplierOverride: dq.multiplier,
          );
          _liveTiles[_stageIndex] = outcome.tile;
          _lastStagePoints = outcome.points;
          _runningScore += outcome.points;
        }
        _persistCurrentProgress();
      } else {
        final clampedElapsed = elapsedMs < 0 ? 0 : elapsedMs;
        _startStageTimer(dq.timeLimitSec, initialElapsedMs: clampedElapsed);
      }
      return;
    }

    // Fresh attempt: wait on the short start screen so Stage 1 timer starts
    // only when the player clicks Start Daily Quest.
    _awaitingStart = true;
    _stageIndex = 0;
    _stageStartedAt = null;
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
  }

  void _beginDailyQuest() {
    final quest = _quest;
    if (quest == null || quest.questions.isEmpty || !_awaitingStart) return;
    setState(() {
      _awaitingStart = false;
      _stageIndex = 0;
      _stageLocked = false;
      _stageStartedAt = _nowUtc();
    });
    _startStageTimer(quest.questions.first.timeLimitSec, initialElapsedMs: 0);
    _persistCurrentProgress();
  }

  void _startStageTimer(int timeLimitSec, {int initialElapsedMs = 0}) {
    _questionTimer?.cancel();
    final limitMs = timeLimitSec * 1000;
    _elapsedQuestionMs = initialElapsedMs.clamp(0, limitMs);
    _secondsLeft = ((limitMs - _elapsedQuestionMs) / 1000).ceil().clamp(0, timeLimitSec);
    _questionTimer = Timer.periodic(const Duration(milliseconds: 250), (timer) {
      if (!mounted || _stageLocked || _result != null) {
        timer.cancel();
        return;
      }
      final startedAt = _stageStartedAt;
      final nextElapsed = startedAt != null
          ? math.min(
              limitMs,
              math.max(_elapsedQuestionMs, _nowUtc().difference(startedAt).inMilliseconds),
            )
          : math.min(limitMs, _elapsedQuestionMs + 250);
      if (nextElapsed >= limitMs) {
        timer.cancel();
        _lockStage(timedOut: true);
      } else {
        setState(() {
          _elapsedQuestionMs = nextElapsed;
          _secondsLeft = ((limitMs - nextElapsed) / 1000).ceil();
        });
      }
    });
  }

  bool _isStageTimedOut(DailyQuestQuestion dq, int stageIndex) {
    if (!_stageLocked) return false;
    final limitMs = dq.timeLimitSec * 1000;
    final recordedMs =
        stageIndex >= 0 && stageIndex < _perQuestionMs.length ? _perQuestionMs[stageIndex] : 0;
    return recordedMs >= limitMs;
  }

  void _selectAnswer(int optionIndex) {
    final quest = _quest;
    if (quest == null || _stageLocked || _submitting || _result != null || _awaitingStart) {
      return;
    }
    if (_selectedAnswers[_stageIndex] == optionIndex) return;
    HapticFeedback.selectionClick();
    ref.read(sfxServiceProvider).play(PixelSfx.tap);
    setState(() {
      _selectedAnswers[_stageIndex] = optionIndex;
    });
    _persistCurrentProgress();
  }

  void _submitSelectedAnswer() {
    final quest = _quest;
    if (quest == null || _stageLocked || _submitting || _result != null || _awaitingStart) {
      return;
    }
    final selected = _selectedAnswers[_stageIndex];
    if (selected == null) return;

    final dq = quest.questions[_stageIndex];
    final limitMs = dq.timeLimitSec * 1000;
    final startedAt = _stageStartedAt;
    final measuredMs = startedAt != null
        ? math.min(
            limitMs,
            math.max(_elapsedQuestionMs, _nowUtc().difference(startedAt).inMilliseconds),
          )
        : math.min(limitMs, _elapsedQuestionMs);

    if (measuredMs >= limitMs) {
      _lockStage(timedOut: true);
    } else {
      _lockStage(timedOut: false, measuredMs: measuredMs);
    }
  }

  void _lockStage({required bool timedOut, int? measuredMs}) {
    final quest = _quest;
    if (quest == null || _stageLocked || _submitting || _result != null || _awaitingStart) {
      return;
    }
    _questionTimer?.cancel();

    final dq = quest.questions[_stageIndex];
    final limitMs = dq.timeLimitSec * 1000;
    final selected = _selectedAnswers[_stageIndex];
    final int qMs = timedOut
        ? limitMs
        : math.min(math.max(0, limitMs - 1), math.max(0, measuredMs ?? _elapsedQuestionMs));

    _perQuestionMs[_stageIndex] = qMs;
    if (timedOut) {
      _elapsedQuestionMs = limitMs;
      _secondsLeft = 0;
    } else {
      _elapsedQuestionMs = qMs;
    }

    HapticFeedback.lightImpact();

    if (quest.isCloud) {
      // Cloud mode hides correct_index until final server RPC submission.
      ref.read(sfxServiceProvider).play(PixelSfx.tap);
      setState(() {
        _stageLocked = true;
        _lastStagePoints = 0;
        _liveTiles[_stageIndex] = selected == null ? DailyTile.skipped : null;
      });
      _persistCurrentProgress();

      if (!timedOut) {
        unawaited(_nextStageOrFinish());
      }
      return;
    }

    final isCorrect = selected != null && dq.question.isCorrect(selected);
    final outcome = DailyQuestService.scoreAnswer(
      isCorrect: isCorrect,
      isSkipped: selected == null,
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
    _persistCurrentProgress();
  }

  Future<void> _nextStageOrFinish() async {
    final quest = _quest;
    if (quest == null || _submitting || _result != null) return;

    if (_stageIndex < quest.questions.length - 1) {
      setState(() {
        _stageIndex += 1;
        _stageLocked = false;
        _lastStagePoints = 0;
        _stageStartedAt = _nowUtc();
      });
      _startStageTimer(quest.questions[_stageIndex].timeLimitSec, initialElapsedMs: 0);
      _persistCurrentProgress();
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
            scopeId: _scopeId(),
            signedInUserId: ref.read(dailyQuestSignedInUserIdProvider),
            startedByUserId: _startedByUserId,
          );
      ref.invalidate(todayDailyQuestProvider);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      ref.read(sfxServiceProvider).play(PixelSfx.victory);
      setState(() {
        _result = saved;
        _submitting = false;
      });
    } on DailyQuestAccountMismatchException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitError = e.message;
      });
    } catch (e) {
      // Keep saved in-progress record intact so the player can retry cleanly.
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

  Future<void> _leaveDaily() async {
    final inProgressActive = _quest != null &&
        !_awaitingStart &&
        !_progressMismatch &&
        _result == null &&
        _quest!.questions.isNotEmpty;
    if (inProgressActive) {
      _persistCurrentProgress();
      final leave = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            'Leave Daily Quest?',
            style: PixelTheme.displayStyle(16, color: ctx.pixel.ink, weight: FontWeight.w700),
          ),
          content: Text(
            'Your progress is saved. The timer for this question keeps running.',
            style: PixelTheme.bodyStyle(14, color: ctx.pixel.ink, height: 1.45),
          ),
          actions: [
            PixelButton(
              label: 'Stay',
              compact: true,
              variant: PixelButtonVariant.outline,
              onPressed: () => Navigator.pop(ctx, false),
            ),
            PixelButton(
              key: const Key('daily_confirm_leave_button'),
              label: 'Leave',
              compact: true,
              variant: PixelButtonVariant.gold,
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      );
      if (leave != true || !mounted) return;
      ref.invalidate(todayDailyQuestProvider);
    }

    if (!mounted) return;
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
          final scopeId = ref.watch(dailyQuestScopeIdProvider);
          final repo = ref.read(dailyQuestRepositoryProvider);
          final freshExisting =
              repo.getSavedResult(bundle.quest.questDate, scopeId: scopeId) ??
                  bundle.existingResult;
          final freshProgress = freshExisting != null
              ? null
              : repo.getInProgress(bundle.quest.questDate, scopeId: scopeId);
          _initQuestSession(bundle.quest, freshExisting, freshProgress, scopeId);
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

          if (_progressMismatch) {
            final offlineSavedNowOnline = _savedProgressWasCloud == false && quest.isCloud;
            if (offlineSavedNowOnline) {
              return PixelStateBanner(
                key: const Key('daily_progress_mismatch_banner'),
                icon: const PixelSpriteIcon(PixelSprite.crown, size: 44),
                title: 'Online Daily Quest Available',
                message:
                    "Today's online Daily Quest is available now. Your saved offline progress will stay intact until you press Start Daily Quest.",
                action: Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    PixelButton(
                      key: const Key('daily_start_online_quest_button'),
                      label: 'Start online quest',
                      variant: PixelButtonVariant.gold,
                      onPressed: () {
                        setState(() {
                          _progressMismatch = false;
                          _savedProgressWasCloud = null;
                          _awaitingStart = true;
                          _stageIndex = 0;
                          _stageStartedAt = null;
                          _stageLocked = false;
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
                        });
                      },
                    ),
                    PixelButton(
                      label: 'Back',
                      variant: PixelButtonVariant.outline,
                      onPressed: _leaveDaily,
                    ),
                  ],
                ),
              );
            }

            final sourceLabel = _savedProgressWasCloud == true ? 'online' : 'offline';
            return PixelStateBanner(
              key: const Key('daily_progress_mismatch_banner'),
              icon: const PixelSpriteIcon(PixelSprite.hourglass, size: 44),
              title: 'Could Not Resume Daily Quest',
              message:
                  'Your saved progress belongs to a different $sourceLabel Daily Quest set. Your progress has been kept safe — reconnect and tap Retry to resume.',
              action: Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  PixelButton(
                    key: const Key('daily_mismatch_retry_button'),
                    label: 'Retry',
                    variant: PixelButtonVariant.gold,
                    onPressed: () {
                      setState(() {
                        _initializedSessionKey = null;
                        _progressMismatch = false;
                        _savedProgressWasCloud = null;
                      });
                      ref.invalidate(todayDailyQuestProvider);
                    },
                  ),
                  PixelButton(
                    label: 'Back',
                    variant: PixelButtonVariant.outline,
                    onPressed: _leaveDaily,
                  ),
                ],
              ),
            );
          }

          if (_awaitingStart) {
            return _buildStartScreen(tokens, quest, discordCtx.isEmbedded);
          }

          return _buildActiveStageView(tokens, quest, discordCtx.isEmbedded);
        },
      ),
    );
  }

  Widget _buildStartScreen(
    PixelThemeTokens tokens,
    DailyQuest quest,
    bool inDiscord,
  ) {
    final stats = ref.read(dailyQuestRepositoryProvider).getStats(scopeId: _scopeId());
    return PixelResponsiveContainer(
      maxWidth: 640,
      child: PixelPanel(
        key: const Key('daily_start_panel'),
        color: tokens.surface,
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const PixelSpriteIcon(PixelSprite.crown, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        quest.title,
                        key: const Key('daily_quest_title'),
                        style: PixelTheme.displayStyle(18, color: tokens.primary),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${quest.questDate} · Asia/Kuala_Lumpur (UTC+8)',
                        style: PixelTheme.bodyStyle(13, color: tokens.mutedInk),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                PixelBadge(
                  compact: true,
                  color: tokens.gold,
                  textColor: tokens.onGold,
                  label: '${quest.questions.length} Questions',
                ),
                PixelBadge(
                  compact: true,
                  color: tokens.surfaceAlt,
                  textColor: tokens.ink,
                  leading: const PixelSpriteIcon(PixelSprite.hourglass, size: 14),
                  label: '20s / stage · 12s Speed Round',
                ),
                PixelBadge(
                  compact: true,
                  color: tokens.flame,
                  textColor: Colors.white,
                  label: 'One Try Per Day',
                ),
                if (stats.currentStreak > 0)
                  PixelBadge(
                    compact: true,
                    color: tokens.surfaceAlt,
                    textColor: tokens.ink,
                    leading: const PixelSpriteIcon(PixelSprite.flame, size: 14),
                    label: '${stats.currentStreak}d streak',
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
            const SizedBox(height: 16),
            PixelPanel(
              color: tokens.surfaceAlt,
              shadowOffset: Offset.zero,
              padding: const EdgeInsets.all(12),
              child: Text(
                'Five escalating stages ending with a 2x Boss Question. You can change your answer until you press Submit — the timer keeps running and answering faster earns more points. If time runs out, your selected answer is counted with no speed bonus. Progress is saved if you step away.',
                style: PixelTheme.bodyStyle(13, color: tokens.ink, height: 1.45),
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                PixelButton(
                  key: const Key('daily_start_button'),
                  label: 'Start Daily Quest',
                  variant: PixelButtonVariant.gold,
                  icon: const PixelSpriteIcon(PixelSprite.spark, size: 18),
                  onPressed: _beginDailyQuest,
                ),
                PixelButton(
                  label: 'Back',
                  variant: PixelButtonVariant.outline,
                  onPressed: _leaveDaily,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<int> _orderForStage(int stageIdx, DailyQuestQuestion dq) {
    if (stageIdx >= 0 && stageIdx < _optionOrders.length) {
      return _optionOrders[stageIdx];
    }
    return [for (var i = 0; i < dq.question.options.length; i++) i];
  }

  Widget _buildActiveStageView(
    PixelThemeTokens tokens,
    DailyQuest quest,
    bool inDiscord,
  ) {
    final dq = quest.questions[_stageIndex];
    final order = _orderForStage(_stageIndex, dq);
    final selected = _selectedAnswers[_stageIndex];
    final isBoss = dq.multiplier > 1;
    final lowOnTime = _secondsLeft <= 5 && !_stageLocked;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final stats = ref.read(dailyQuestRepositoryProvider).getStats(scopeId: _scopeId());

    final timedOut = _isStageTimedOut(dq, _stageIndex);

    return OptionKeyboardShortcuts(
      enabled: !_stageLocked && !_submitting && _result == null,
      optionCount: order.length,
      onSelectDisplayIndex: (displayIdx) {
        if (displayIdx >= 0 && displayIdx < order.length) {
          _selectAnswer(order[displayIdx]);
        }
      },
      child: PixelResponsiveContainer(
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
          for (var displayIdx = 0; displayIdx < order.length; displayIdx++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _buildOptionTile(
                tokens,
                dq,
                displayIdx,
                order[displayIdx],
                selected,
              ),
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
          if (!_stageLocked) ...[
            const SizedBox(height: 12),
            PixelButton(
              key: const Key('daily_submit_button'),
              label: quest.isCloud && _stageIndex == quest.questions.length - 1
                  ? 'Finish Daily Quest'
                  : 'Submit Answer',
              variant: PixelButtonVariant.gold,
              expand: true,
              onPressed: selected == null || _submitting ? null : _submitSelectedAnswer,
            ),
          ],
          if (_stageLocked) ...[
            if (!quest.isCloud)
              PixelPanel(
                key: timedOut ? const Key('daily_time_up_banner') : null,
                color: tokens.surfaceAlt,
                shadowOffset: const Offset(2, 2),
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          timedOut
                              ? (_lastStagePoints > 0
                                  ? (isBoss
                                      ? 'TIME UP · BOSS 2X! +$_lastStagePoints PTS'
                                      : 'TIME UP · +$_lastStagePoints PTS')
                                  : 'TIME UP · 0 PTS')
                              : (_lastStagePoints > 0
                                  ? (isBoss
                                      ? 'BOSS 2X! +$_lastStagePoints PTS'
                                      : '+$_lastStagePoints PTS')
                                  : 'NOT QUITE · 0 PTS'),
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
              )
            else if (timedOut)
              PixelPanel(
                key: const Key('daily_time_up_banner'),
                color: tokens.surfaceAlt,
                borderColor: selected != null ? tokens.primary : tokens.danger,
                shadowOffset: const Offset(2, 2),
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    const PixelSpriteIcon(PixelSprite.hourglass, size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        selected != null
                            ? 'TIME UP · ANSWER SAVED'
                            : 'TIME UP · NO ANSWER',
                        style: PixelTheme.displayStyle(
                          12,
                          color: selected != null ? tokens.ink : tokens.danger,
                        ),
                      ),
                    ),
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
              onPressed: _submitting ? null : _nextStageOrFinish,
            ),
          ],
        ],
      ),
    ),
    );
  }

  Widget _buildOptionTile(
    PixelThemeTokens tokens,
    DailyQuestQuestion dq,
    int displayIdx,
    int origIdx,
    int? selected,
  ) {
    final letter = String.fromCharCode(65 + displayIdx);
    final optionText = dq.question.options[origIdx];
    final isCloud = _quest?.isCloud ?? false;

    var borderColor = tokens.border;
    var bgColor = tokens.surface;
    Widget? trailing;

    if (_stageLocked && !isCloud) {
      if (origIdx == dq.question.correctIndex) {
        borderColor = tokens.success;
        bgColor = tokens.success.withValues(alpha: 0.16);
        trailing = const PixelSpriteIcon(PixelSprite.check, size: 18);
      } else if (selected == origIdx) {
        borderColor = tokens.danger;
        bgColor = tokens.danger.withValues(alpha: 0.16);
        trailing = const PixelSpriteIcon(PixelSprite.cross, size: 18);
      }
    } else if (selected == origIdx) {
      borderColor = tokens.primary;
      bgColor = tokens.primary.withValues(alpha: 0.14);
    }

    return PixelOptionTile(
      key: Key('daily_option_$displayIdx'),
      letter: letter,
      text: optionText,
      selected: selected == origIdx,
      enabled: !_stageLocked,
      backgroundColor: bgColor,
      borderColor: borderColor,
      trailing: trailing,
      onTap: _stageLocked ? null : () => _selectAnswer(origIdx),
    );
  }

  String? _displayLetterForStage(int stageIdx, DailyQuestQuestion dq, int origIdx) {
    final order = _orderForStage(stageIdx, dq);
    final displayPos = order.indexOf(origIdx);
    if (displayPos < 0 || displayPos >= 26) return null;
    return String.fromCharCode(65 + displayPos);
  }

  Widget _buildCompletedView(
    PixelThemeTokens tokens,
    DailyQuest quest,
    DailyQuestResult result,
    bool inDiscord,
  ) {
    final stats = ref.read(dailyQuestRepositoryProvider).getStats(scopeId: _scopeId());
    final countdown = DailyQuestService.formatCountdown(_untilNextQuest);
    final reviews = result.reviews.isNotEmpty
        ? result.reviews
        : (!quest.isCloud
            ? [
                for (final dq in quest.questions)
                  QuestionReview(
                    questionId: dq.question.id,
                    correctIndex: dq.question.correctIndex,
                    explanation: dq.question.explanation,
                  ),
              ]
            : const <QuestionReview>[]);
    final reviewCount = math.min(quest.questions.length, reviews.length);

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
          if (reviewCount > 0) ...[
            const SizedBox(height: 20),
            Text(
              'Answer Review',
              key: const Key('daily_answer_review_section'),
              style: PixelTheme.displayStyle(16, color: tokens.ink),
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < reviewCount; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _buildDailyReviewCard(
                  tokens: tokens,
                  index: i,
                  dq: quest.questions[i],
                  review: reviews[i],
                  selected: i < result.selectedAnswers.length
                      ? result.selectedAnswers[i]
                      : (i < _selectedAnswers.length ? _selectedAnswers[i] : null),
                  hasRecordedSelection:
                      i < result.selectedAnswers.length || i < _selectedAnswers.length,
                  tile: i < result.tiles.length ? result.tiles[i] : null,
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildDailyReviewCard({
    required PixelThemeTokens tokens,
    required int index,
    required DailyQuestQuestion dq,
    required QuestionReview review,
    required int? selected,
    required bool hasRecordedSelection,
    required DailyTile? tile,
  }) {
    final q = dq.question;
    final isCorrect = selected != null
        ? selected == review.correctIndex
        : (tile == DailyTile.fastCorrect || tile == DailyTile.correct);
    final correctText = review.correctIndex >= 0 && review.correctIndex < q.options.length
        ? q.options[review.correctIndex]
        : '';
    final selectedText = selected != null && selected >= 0 && selected < q.options.length
        ? q.options[selected]
        : null;
    final selectedLetter =
        selected != null ? _displayLetterForStage(index, dq, selected) : null;
    final correctLetter = _displayLetterForStage(index, dq, review.correctIndex);

    return PixelPanel(
      key: Key('daily_review_card_$index'),
      color: tokens.surface,
      borderColor: isCorrect ? tokens.success : tokens.danger,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PixelSpriteIcon(
                isCorrect ? PixelSprite.check : PixelSprite.cross,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Q${index + 1}: ${q.text}',
                  style: PixelTheme.bodyStyle(15, color: tokens.ink, weight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 8),
              PixelBadge(
                compact: true,
                color: dq.multiplier > 1 ? tokens.flame : tokens.surfaceAlt,
                textColor: dq.multiplier > 1 ? Colors.white : tokens.mutedInk,
                label: dq.stage.label,
              ),
            ],
          ),
          if (hasRecordedSelection) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                if (selectedLetter != null) ...[
                  _DailyReviewLetterTag(
                    letter: selectedLetter,
                    color: isCorrect ? tokens.success : tokens.danger,
                  ),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    'Your answer: ${selectedText ?? 'Skipped'}',
                    style: PixelTheme.bodyStyle(
                      13,
                      color: isCorrect ? tokens.success : tokens.danger,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (!isCorrect || !hasRecordedSelection) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                if (correctLetter != null) ...[
                  _DailyReviewLetterTag(
                    letter: correctLetter,
                    color: tokens.success,
                  ),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    'Correct answer: $correctText',
                    style: PixelTheme.bodyStyle(
                      13,
                      color: tokens.success,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (review.explanation.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              review.explanation,
              style: PixelTheme.bodyStyle(13, color: tokens.mutedInk, height: 1.4),
            ),
          ],
        ],
      ),
    );
  }
}

class _DailyReviewLetterTag extends StatelessWidget {
  const _DailyReviewLetterTag({required this.letter, required this.color});

  final String letter;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        border: Border.all(color: color, width: 1.5),
      ),
      child: Text(
        letter,
        style: PixelTheme.displayStyle(10, color: color, weight: FontWeight.w700),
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
