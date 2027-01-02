import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/live_room_repository.dart';
import '../../models/live_room.dart';
import '../../providers/live_room_providers.dart';
import '../../services/chiptune_sfx_service.dart';
import '../../services/party_scoring_service.dart';
import '../../theme/pixel_theme.dart';
import '../../widgets/navigation_shell.dart';
import '../../widgets/pixel/pixel_badge.dart';
import '../../widgets/pixel/pixel_button.dart';
import '../../widgets/pixel/pixel_option_tile.dart';
import '../../widgets/pixel/pixel_panel.dart';
import '../../widgets/pixel/pixel_progress_bar.dart';
import '../../widgets/pixel/pixel_responsive.dart';
import '../../widgets/pixel/pixel_sprites.dart';

/// 16-bit Pixel RPG live multiplayer match room supporting Lobby, Countdown,
/// Question Battle, Reveal Bar Chart, Standings, Podium + Superlatives, and Rematch.
class LiveRoomView extends ConsumerStatefulWidget {
  const LiveRoomView({
    super.key,
    required this.initialRoom,
    required this.currentUserId,
    required this.currentDisplayName,
  });

  final LiveRoomState initialRoom;
  final String currentUserId;
  final String currentDisplayName;

  @override
  ConsumerState<LiveRoomView> createState() => _LiveRoomViewState();
}

class _EmoteChoice {
  const _EmoteChoice({required this.label, required this.emoji});

  final String label;
  final String emoji;
}

class _FloatingReactionItem {
  const _FloatingReactionItem({
    required this.id,
    required this.emoji,
    this.caption,
    required this.xFraction,
    required this.startBottomFraction,
    required this.riseDistance,
    required this.driftX,
    required this.fontSize,
  });

  final int id;
  final String emoji;
  final String? caption;
  final double xFraction;
  final double startBottomFraction;
  final double riseDistance;
  final double driftX;
  final double fontSize;
}

class _LiveRoomViewState extends ConsumerState<LiveRoomView> {
  static const _emoteChoices = [
    _EmoteChoice(label: 'GG!', emoji: '🎉'),
    _EmoteChoice(label: 'HYPE!', emoji: '🔥'),
    _EmoteChoice(label: 'BRAIN!', emoji: '🧠'),
    _EmoteChoice(label: 'BOSS!', emoji: '👑'),
  ];
  static const _maxFloatingReactions = 28;
  static const _autoRevealDelay = Duration(milliseconds: 450);

  late LiveRoomState _room = widget.initialRoom;
  StreamSubscription<LiveRoomState>? _roomSub;
  StreamSubscription<LiveEmoteEvent>? _emoteSub;
  Timer? _tickTimer;
  Timer? _countdownTimer;
  Timer? _autoRevealTimer;
  int? _autoRevealScheduledForIndex;

  final math.Random _rng = math.Random();
  final List<_FloatingReactionItem> _floatingReactions = [];
  int _nextReactionId = 0;

  int _countdownNumber = 3;
  int _remainingSec = 20;
  bool _busy = false;
  String? _error;

  bool get _isHost => _room.isUserHost(widget.currentUserId);

  bool get _allPlayersAnswered =>
      _room.status == LiveRoomStatus.question &&
      _room.players.isNotEmpty &&
      _room.answeredCount >= _room.players.length;

  @override
  void initState() {
    super.initState();
    _remainingSec = _room.remainingSecondsAt(DateTime.now());
    final repo = ref.read(liveRoomRepositoryProvider);
    _roomSub = repo
        .watchRoom(roomId: _room.id, userId: widget.currentUserId)
        .listen(_onRoomUpdate);
    _emoteSub = repo.watchEmotes(_room.id).listen(_spawnReactionBurst);
    _tickTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;
      if (_room.status == LiveRoomStatus.question) {
        final left = _room.remainingSecondsAt(DateTime.now());
        if (left != _remainingSec) {
          setState(() => _remainingSec = left);
        }
        if (left == 0 && _isHost && !_busy) {
          _autoRevealTimer?.cancel();
          _advanceTo(LiveRoomStatus.reveal);
        } else {
          _maybeScheduleAutoReveal();
        }
      }
    });
    _maybeScheduleAutoReveal();
  }

  @override
  void dispose() {
    _roomSub?.cancel();
    _emoteSub?.cancel();
    _tickTimer?.cancel();
    _countdownTimer?.cancel();
    _autoRevealTimer?.cancel();
    super.dispose();
  }

  String _emojiForLabel(String label) {
    final normalized = label.trim().toUpperCase();
    for (final choice in _emoteChoices) {
      if (choice.label == normalized || normalized.contains(choice.emoji)) {
        return choice.emoji;
      }
    }
    return '✨';
  }

  void _spawnReactionBurst(LiveEmoteEvent event) {
    if (!mounted) return;
    final emoji = _emojiForLabel(event.label);
    final burst = <_FloatingReactionItem>[
      // 1 labeled reaction banner + 3 scattered emoji pops across the screen.
      _FloatingReactionItem(
        id: _nextReactionId++,
        emoji: emoji,
        caption: '${event.senderName}: ${event.label}',
        xFraction: 0.18 + _rng.nextDouble() * 0.64,
        startBottomFraction: 0.16 + _rng.nextDouble() * 0.14,
        riseDistance: 150 + _rng.nextDouble() * 70,
        driftX: (_rng.nextDouble() - 0.5) * 44,
        fontSize: 26,
      ),
      for (var i = 0; i < 3; i++)
        _FloatingReactionItem(
          id: _nextReactionId++,
          emoji: emoji,
          xFraction: 0.10 + _rng.nextDouble() * 0.80,
          startBottomFraction: 0.08 + _rng.nextDouble() * 0.26,
          riseDistance: 160 + _rng.nextDouble() * 110,
          driftX: (_rng.nextDouble() - 0.5) * 68,
          fontSize: 28 + _rng.nextDouble() * 14,
        ),
    ];

    setState(() {
      _floatingReactions.addAll(burst);
      if (_floatingReactions.length > _maxFloatingReactions) {
        _floatingReactions.removeRange(
          0,
          _floatingReactions.length - _maxFloatingReactions,
        );
      }
    });
  }

  void _removeFloatingReaction(int id) {
    if (!mounted) return;
    setState(() {
      _floatingReactions.removeWhere((item) => item.id == id);
    });
  }

  void _maybeScheduleAutoReveal() {
    if (_room.status != LiveRoomStatus.question) {
      _autoRevealTimer?.cancel();
      _autoRevealScheduledForIndex = null;
      return;
    }
    if (!_isHost || _busy || !_allPlayersAnswered) return;
    final questionIdx = _room.currentIndex;
    if (_autoRevealScheduledForIndex == questionIdx &&
        (_autoRevealTimer?.isActive ?? false)) {
      return;
    }
    _autoRevealTimer?.cancel();
    _autoRevealScheduledForIndex = questionIdx;
    _autoRevealTimer = Timer(_autoRevealDelay, () {
      if (!mounted) return;
      if (_isHost &&
          !_busy &&
          _room.status == LiveRoomStatus.question &&
          _room.currentIndex == questionIdx &&
          _allPlayersAnswered) {
        _advanceTo(LiveRoomStatus.reveal);
      }
    });
  }

  void _onRoomUpdate(LiveRoomState next) {
    if (!mounted) return;
    final prevStatus = _room.status;
    setState(() {
      _room = next;
      _remainingSec = next.remainingSecondsAt(DateTime.now());
      _error = null;
    });
    if (prevStatus != next.status) {
      if (next.status == LiveRoomStatus.podium) {
        ref.read(sfxServiceProvider).play(PixelSfx.victory);
      } else if (next.status == LiveRoomStatus.reveal) {
        final myRight = next.myAnswer?.isCorrect == true;
        ref.read(sfxServiceProvider).play(myRight ? PixelSfx.correct : PixelSfx.tap);
      } else if (next.status == LiveRoomStatus.countdown) {
        _startCountdown();
      }
    }
    _maybeScheduleAutoReveal();
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    setState(() => _countdownNumber = 3);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _room.status != LiveRoomStatus.countdown) {
        timer.cancel();
        return;
      }
      if (_countdownNumber <= 1) {
        timer.cancel();
        if (_isHost) {
          _advanceTo(LiveRoomStatus.question);
        }
      } else {
        setState(() => _countdownNumber -= 1);
      }
    });
  }

  Future<void> _advanceTo(LiveRoomStatus nextStatus) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated = await ref.read(liveRoomRepositoryProvider).advanceRoom(
            roomId: _room.id,
            userId: widget.currentUserId,
            nextStatus: nextStatus,
          );
      if (mounted) {
        setState(() {
          _busy = false;
          _room = updated;
          _remainingSec = updated.remainingSecondsAt(DateTime.now());
        });
        if (updated.status == LiveRoomStatus.countdown) {
          _startCountdown();
        }
        _maybeScheduleAutoReveal();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _submitAnswer(int optionIndex) async {
    if (_busy || _room.myAnswer != null || _room.status != LiveRoomStatus.question) {
      return;
    }
    HapticFeedback.lightImpact();
    ref.read(sfxServiceProvider).play(PixelSfx.tap);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repo = ref.read(liveRoomRepositoryProvider);
      await repo.submitAnswer(
        roomId: _room.id,
        userId: widget.currentUserId,
        questionIndex: _room.currentIndex,
        selectedIndex: optionIndex,
      );
      final refreshed = await repo.fetchRoomState(
        roomId: _room.id,
        userId: widget.currentUserId,
      );
      if (mounted) {
        setState(() {
          _busy = false;
          _room = refreshed;
        });
        _maybeScheduleAutoReveal();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _addBot() async {
    final updated = await ref
        .read(liveRoomRepositoryProvider)
        .addLocalBot(roomId: _room.id);
    if (updated != null && mounted) {
      setState(() => _room = updated);
    }
  }

  Future<void> _confirmTransferHost(LivePlayer target) async {
    if (!_isHost || _busy || target.userId == widget.currentUserId) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Transfer Host?',
          style: PixelTheme.displayStyle(16, color: ctx.pixel.ink, weight: FontWeight.w700),
        ),
        content: Text(
          'Pass host controls to ${target.displayName}? They will be able to start rounds and advance the match.',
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
            key: const Key('live_confirm_transfer_host_button'),
            label: 'Transfer Host',
            compact: true,
            variant: PixelButtonVariant.gold,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated = await ref.read(liveRoomRepositoryProvider).transferHost(
            roomId: _room.id,
            currentHostUserId: widget.currentUserId,
            newHostUserId: target.userId,
          );
      if (mounted) {
        setState(() {
          _busy = false;
          _room = updated;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Host transferred to ${target.displayName}.')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  void _copyPin() {
    Clipboard.setData(ClipboardData(text: _room.pin));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Room PIN ${_room.pin} copied!')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const PixelSpriteIcon(PixelSprite.crown, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _room.title,
                overflow: TextOverflow.ellipsis,
                style: PixelTheme.displayStyle(15, color: tokens.onPrimary),
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: PixelBadge(
              key: const Key('live_room_pin'),
              compact: true,
              color: tokens.gold,
              textColor: tokens.onGold,
              leading: const PixelSpriteIcon(PixelSprite.key, size: 14),
              label: _room.pin,
              onTap: _copyPin,
            ),
          ),
          const PixelHudActions(),
        ],
      ),
      body: Stack(
        children: [
          PixelResponsiveContainer(
            maxWidth: 860,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error != null) ...[
                  PixelPanel(
                    color: tokens.danger.withValues(alpha: 0.12),
                    borderColor: tokens.danger,
                    shadowOffset: Offset.zero,
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      _error!,
                      style: PixelTheme.bodyStyle(13, color: tokens.danger, weight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                switch (_room.status) {
                  LiveRoomStatus.lobby => _buildLobbyView(tokens),
                  LiveRoomStatus.countdown => _buildCountdownView(tokens),
                  LiveRoomStatus.question => _buildQuestionView(tokens),
                  LiveRoomStatus.reveal => _buildRevealView(tokens),
                  LiveRoomStatus.leaderboard => _buildLeaderboardView(tokens),
                  LiveRoomStatus.podium => _buildPodiumView(tokens),
                  LiveRoomStatus.closed => PixelStateBanner(
                      icon: const PixelSpriteIcon(PixelSprite.flag, size: 44),
                      title: 'Room Closed',
                      message: 'This Game Night session has ended.',
                      action: PixelButton(
                        label: 'Back to Hub',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                },
              ],
            ),
          ),
          if (_floatingReactions.isNotEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (final item in _floatingReactions)
                          _FloatingReactionBubble(
                            key: ValueKey('floating_reaction_${item.id}'),
                            item: item,
                            viewportSize: constraints.biggest,
                            onComplete: () => _removeFloatingReaction(item.id),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildLobbyView(PixelThemeTokens tokens) {
    final repo = ref.watch(liveRoomRepositoryProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PixelPanel(
          color: tokens.surface,
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'GAME NIGHT LOBBY',
                        style: PixelTheme.displayStyle(11, color: tokens.mutedInk),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'PIN: ${_room.pin}',
                        style: PixelTheme.displayStyle(24, color: tokens.primary),
                      ),
                    ],
                  ),
                  PixelButton(
                    label: 'Copy PIN',
                    compact: true,
                    variant: PixelButtonVariant.gold,
                    icon: const PixelSpriteIcon(PixelSprite.key, size: 16),
                    onPressed: _copyPin,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  PixelBadge(
                    compact: true,
                    color: tokens.surfaceAlt,
                    textColor: tokens.ink,
                    label: '${_room.totalQuestions} Questions',
                  ),
                  PixelBadge(
                    compact: true,
                    color: tokens.surfaceAlt,
                    textColor: tokens.ink,
                    leading: const PixelSpriteIcon(PixelSprite.hourglass, size: 14),
                    label: '${_room.timeLimitSec}s / round',
                  ),
                  if (_room.bossFinal2x)
                    PixelBadge(
                      compact: true,
                      color: tokens.flame,
                      textColor: Colors.white,
                      leading: const PixelSpriteIcon(PixelSprite.crown, size: 14),
                      label: 'Final Boss 2x',
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Text(
              'Players (${_room.players.length}/16)',
              style: PixelTheme.displayStyle(14, color: tokens.ink),
            ),
            const Spacer(),
            if (_isHost && repo.supportsLocalBots)
              PixelButton(
                key: const Key('live_add_bot_button'),
                label: '+ Add Pixel Bot',
                compact: true,
                variant: PixelButtonVariant.secondary,
                onPressed: _addBot,
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final p in _room.players)
              PixelPanel(
                color: p.userId == widget.currentUserId
                    ? tokens.primary.withValues(alpha: 0.12)
                    : tokens.surface,
                borderColor:
                    p.userId == widget.currentUserId ? tokens.primary : tokens.border,
                shadowOffset: const Offset(2, 2),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PixelSpriteIcon(spriteForAvatarId(p.avatarId), size: 22),
                    const SizedBox(width: 8),
                    Text(
                      p.displayName,
                      style: PixelTheme.bodyStyle(14, color: tokens.ink, weight: FontWeight.w700),
                    ),
                    if (p.isHost) ...[
                      const SizedBox(width: 6),
                      PixelBadge(
                        compact: true,
                        color: tokens.gold,
                        textColor: tokens.onGold,
                        label: 'HOST',
                      ),
                    ] else if (_isHost && !p.userId.startsWith('bot-')) ...[
                      const SizedBox(width: 8),
                      PixelButton(
                        key: Key('live_make_host_${p.userId}'),
                        label: 'Make Host',
                        compact: true,
                        variant: PixelButtonVariant.outline,
                        onPressed: _busy ? null : () => _confirmTransferHost(p),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        _buildEmoteBar(tokens),
        const SizedBox(height: 18),
        if (_isHost)
          PixelButton(
            key: const Key('live_start_button'),
            label: 'Start Game Night',
            variant: PixelButtonVariant.gold,
            icon: const PixelSpriteIcon(PixelSprite.spark, size: 18),
            isLoading: _busy,
            expand: true,
            onPressed: _busy ? null : () => _advanceTo(LiveRoomStatus.question),
          )
        else
          PixelPanel(
            color: tokens.surfaceAlt,
            shadowOffset: Offset.zero,
            padding: const EdgeInsets.all(14),
            child: Text(
              'Waiting for host to start the match...',
              style: PixelTheme.bodyStyle(13, color: tokens.ink, weight: FontWeight.w600),
            ),
          ),
      ],
    );
  }

  Widget _buildCountdownView(PixelThemeTokens tokens) {
    return PixelPanel(
      color: tokens.surface,
      padding: const EdgeInsets.all(36),
      child: Column(
        children: [
          const PixelSpriteIcon(PixelSprite.spark, size: 52),
          const SizedBox(height: 12),
          Text(
            'GET READY!',
            style: PixelTheme.displayStyle(18, color: tokens.mutedInk),
          ),
          const SizedBox(height: 8),
          Text(
            '$_countdownNumber',
            style: PixelTheme.displayStyle(44, color: tokens.primary),
          ),
        ],
      ),
    );
  }

  Widget _buildQuestionView(PixelThemeTokens tokens) {
    final q = _room.currentQuestion;
    if (q == null) return const SizedBox.shrink();

    final mySelected = _room.myAnswer?.selectedIndex;
    final locked = _room.myAnswer != null;
    final lowOnTime = _remainingSec <= 5;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return OptionKeyboardShortcuts(
      enabled: !locked && !_busy && _room.status == LiveRoomStatus.question,
      optionCount: q.options.length,
      onSelectDisplayIndex: _submitAnswer,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            PixelBadge(
              compact: true,
              color: q.isBoss ? tokens.flame : tokens.gold,
              textColor: q.isBoss ? Colors.white : tokens.onGold,
              leading: PixelSpriteIcon(
                q.isBoss ? PixelSprite.crown : PixelSprite.scroll,
                size: 14,
              ),
              label: q.isBoss
                  ? 'FINAL BOSS · 2X PTS (${_room.currentIndex + 1}/${_room.totalQuestions})'
                  : 'Q${_room.currentIndex + 1}/${_room.totalQuestions} · ${q.category}',
            ),
            Wrap(
              spacing: 8,
              children: [
                PixelBadge(
                  compact: true,
                  color: tokens.surfaceAlt,
                  textColor: tokens.ink,
                  label: '${_room.answeredCount}/${_room.players.length} answered',
                ),
                AnimatedOpacity(
                  duration: disableAnimations
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  opacity: lowOnTime && !disableAnimations && _remainingSec.isOdd ? 0.65 : 1.0,
                  child: PixelBadge(
                    compact: true,
                    color: lowOnTime
                        ? tokens.danger.withValues(alpha: 0.16)
                        : tokens.surfaceAlt,
                    textColor: lowOnTime ? tokens.danger : tokens.ink,
                    leading: const PixelSpriteIcon(PixelSprite.hourglass, size: 14),
                    label: '${_remainingSec}s',
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        PixelProgressBar(
          value: _remainingSec / _room.timeLimitSec,
          fillColor: lowOnTime ? tokens.danger : (q.isBoss ? tokens.flame : tokens.primary),
          segments: _room.timeLimitSec.clamp(5, 20),
        ),
        const SizedBox(height: 14),
        PixelPanel(
          color: tokens.surface,
          borderColor: q.isBoss ? tokens.flame : tokens.border,
          padding: const EdgeInsets.all(18),
          child: Text(
            q.text,
            style: PixelTheme.bodyStyle(
              18,
              color: tokens.ink,
              weight: FontWeight.w700,
              height: 1.45,
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < q.options.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: PixelOptionTile(
              key: Key('live_option_$i'),
              letter: String.fromCharCode(65 + i),
              text: q.options[i],
              selected: mySelected == i,
              enabled: !locked && !_busy,
              backgroundColor: mySelected == i
                  ? tokens.primary.withValues(alpha: 0.16)
                  : tokens.surface,
              borderColor: mySelected == i ? tokens.primary : tokens.border,
              onTap: locked || _busy ? null : () => _submitAnswer(i),
            ),
          ),
        PixelPanel(
          key: const Key('live_waiting_status'),
          color: tokens.surfaceAlt,
          shadowOffset: Offset.zero,
          padding: const EdgeInsets.all(12),
          child: Text(
            _allPlayersAnswered
                ? 'Everyone locked in! Revealing answer...'
                : locked
                    ? 'Answer locked in! Waiting for everyone (${_room.answeredCount}/${_room.players.length})...'
                    : 'Waiting for all players to lock in (${_room.answeredCount}/${_room.players.length} answered)...',
            textAlign: TextAlign.center,
            style: PixelTheme.displayStyle(
              11,
              color: locked || _allPlayersAnswered ? tokens.primary : tokens.mutedInk,
            ),
          ),
        ),
      ],
    ),
    );
  }

  Widget _buildRevealView(PixelThemeTokens tokens) {
    final q = _room.currentQuestion;
    final reveal = _room.revealData;
    if (q == null || reveal == null) return const SizedBox.shrink();

    final maxVotes = reveal.optionCounts.fold<int>(1, (m, v) => v > m ? v : m);
    final myPoints = _room.myAnswer?.pointsEarned ?? 0;
    final myCorrect = _room.myAnswer?.isCorrect == true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PixelPanel(
          color: myCorrect
              ? tokens.success.withValues(alpha: 0.14)
              : tokens.surfaceAlt,
          borderColor: myCorrect ? tokens.success : tokens.border,
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              PixelSpriteIcon(
                myCorrect ? PixelSprite.check : PixelSprite.scroll,
                size: 28,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      myCorrect ? 'CORRECT! +$myPoints PTS' : 'ROUND REVEAL',
                      style: PixelTheme.displayStyle(
                        14,
                        color: myCorrect ? tokens.success : tokens.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      q.text,
                      style: PixelTheme.bodyStyle(13, color: tokens.ink),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        for (var i = 0; i < q.options.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _RevealOptionBar(
              letter: String.fromCharCode(65 + i),
              text: q.options[i],
              votes: i < reveal.optionCounts.length ? reveal.optionCounts[i] : 0,
              maxVotes: maxVotes,
              isCorrect: i == reveal.correctIndex,
              isMyPick: _room.myAnswer?.selectedIndex == i,
            ),
          ),
        if (reveal.explanation.isNotEmpty) ...[
          PixelPanel(
            color: tokens.surfaceAlt,
            shadowOffset: const Offset(2, 2),
            padding: const EdgeInsets.all(12),
            child: Text(
              reveal.explanation,
              style: PixelTheme.bodyStyle(13, color: tokens.ink, height: 1.4),
            ),
          ),
          const SizedBox(height: 14),
        ],
        _buildEmoteBar(tokens),
        const SizedBox(height: 14),
        if (_isHost)
          PixelButton(
            key: const Key('live_leaderboard_button'),
            label: 'Show Standings',
            variant: PixelButtonVariant.gold,
            isLoading: _busy,
            expand: true,
            onPressed: _busy ? null : () => _advanceTo(LiveRoomStatus.leaderboard),
          ),
      ],
    );
  }

  Widget _buildLeaderboardView(PixelThemeTokens tokens) {
    final isLast = _room.currentIndex >= _room.totalQuestions - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Live Standings (After Q${_room.currentIndex + 1}/${_room.totalQuestions})',
          style: PixelTheme.displayStyle(16, color: tokens.primary),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < _room.players.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _StandingRow(
              rank: i + 1,
              player: _room.players[i],
              isMe: _room.players[i].userId == widget.currentUserId,
            ),
          ),
        const SizedBox(height: 12),
        _buildEmoteBar(tokens),
        const SizedBox(height: 14),
        if (_isHost)
          PixelButton(
            key: const Key('live_next_question_button'),
            label: isLast ? 'Show Final Podium' : 'Next Question',
            variant: PixelButtonVariant.gold,
            isLoading: _busy,
            expand: true,
            onPressed: _busy
                ? null
                : () => _advanceTo(
                      isLast ? LiveRoomStatus.podium : LiveRoomStatus.question,
                    ),
          ),
      ],
    );
  }

  Widget _buildPodiumView(PixelThemeTokens tokens) {
    final winner = _room.players.isNotEmpty ? _room.players.first : null;
    final superlatives = PartyScoringService.computeSuperlatives(_room.players);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PixelPanel(
          key: const Key('live_podium_panel'),
          color: tokens.surface,
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const PixelSpriteIcon(PixelSprite.trophy, size: 64),
              const SizedBox(height: 10),
              Text(
                'GAME NIGHT CHAMPION!',
                style: PixelTheme.displayStyle(14, color: tokens.mutedInk),
              ),
              const SizedBox(height: 4),
              if (winner != null) ...[
                Text(
                  winner.displayName,
                  textAlign: TextAlign.center,
                  style: PixelTheme.displayStyle(24, color: tokens.primary),
                ),
                const SizedBox(height: 8),
                PixelBadge(
                  color: tokens.gold,
                  textColor: tokens.onGold,
                  leading: const PixelSpriteIcon(PixelSprite.coin, size: 16),
                  label: '${winner.score} PTS',
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text('Final Standings', style: PixelTheme.displayStyle(15, color: tokens.ink)),
        const SizedBox(height: 8),
        for (var i = 0; i < _room.players.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _StandingRow(
              rank: i + 1,
              player: _room.players[i],
              isMe: _room.players[i].userId == widget.currentUserId,
            ),
          ),
        if (superlatives.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('Party Awards', style: PixelTheme.displayStyle(15, color: tokens.ink)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final award in superlatives)
                PixelPanel(
                  color: tokens.surfaceAlt,
                  shadowOffset: const Offset(2, 2),
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PixelSpriteIcon(award.sprite, size: 22),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            award.title,
                            style: PixelTheme.displayStyle(11, color: tokens.primary),
                          ),
                          Text(
                            '${award.winnerName} · ${award.detail}',
                            style: PixelTheme.bodyStyle(12, color: tokens.ink),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 14),
        _buildEmoteBar(tokens),
        const SizedBox(height: 18),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            if (_isHost)
              PixelButton(
                key: const Key('live_rematch_button'),
                label: 'Play Again (Rematch)',
                variant: PixelButtonVariant.gold,
                icon: const PixelSpriteIcon(PixelSprite.spark, size: 18),
                isLoading: _busy,
                onPressed: _busy ? null : () => _advanceTo(LiveRoomStatus.lobby),
              ),
            PixelButton(
              label: 'Leave Room',
              variant: PixelButtonVariant.outline,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildEmoteBar(PixelThemeTokens tokens) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          'React:',
          style: PixelTheme.displayStyle(11, color: tokens.mutedInk),
        ),
        for (final choice in _emoteChoices)
          PixelButton(
            key: Key('live_emote_${choice.label.replaceAll('!', '').toLowerCase()}'),
            label: '${choice.emoji} ${choice.label}',
            compact: true,
            variant: PixelButtonVariant.outline,
            onPressed: () {
              HapticFeedback.selectionClick();
              ref.read(sfxServiceProvider).play(PixelSfx.tap);
              ref.read(liveRoomRepositoryProvider).sendEmote(
                    roomId: _room.id,
                    senderName: widget.currentDisplayName,
                    label: choice.label,
                  );
            },
          ),
      ],
    );
  }
}

class _FloatingReactionBubble extends StatefulWidget {
  const _FloatingReactionBubble({
    super.key,
    required this.item,
    required this.viewportSize,
    required this.onComplete,
  });

  final _FloatingReactionItem item;
  final Size viewportSize;
  final VoidCallback onComplete;

  @override
  State<_FloatingReactionBubble> createState() => _FloatingReactionBubbleState();
}

class _FloatingReactionBubbleState extends State<_FloatingReactionBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1700),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          widget.onComplete();
        }
      });
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final item = widget.item;
    final width = widget.viewportSize.width;
    final height = widget.viewportSize.height;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        final eased = Curves.easeOutCubic.transform(t);
        final opacity = t < 0.12
            ? (t / 0.12)
            : (t > 0.72 ? (1.0 - (t - 0.72) / 0.28).clamp(0.0, 1.0) : 1.0);
        final scale = disableAnimations
            ? 1.0
            : (t < 0.16 ? 0.65 + 0.45 * (t / 0.16) : 1.10 - 0.10 * ((t - 0.16) / 0.84));
        final sway = disableAnimations ? 0.0 : math.sin(t * math.pi * 2) * 10.0;
        final dx = (width * item.xFraction + (disableAnimations ? 0 : item.driftX * eased + sway))
            .clamp(12.0, math.max(12.0, width - (item.caption != null ? 180.0 : 52.0)))
            .toDouble();
        final bottom =
            height * item.startBottomFraction + (disableAnimations ? 0 : item.riseDistance * eased);

        return Positioned(
          left: dx,
          bottom: bottom,
          child: Opacity(
            opacity: opacity,
            child: Transform.scale(
              scale: scale,
              child: child,
            ),
          ),
        );
      },
      child: item.caption != null
          ? PixelPanel(
              color: tokens.surface,
              borderColor: tokens.gold,
              shadowOffset: const Offset(2, 2),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(item.emoji, style: const TextStyle(fontSize: 18)),
                  const SizedBox(width: 6),
                  Text(
                    item.caption!,
                    style: PixelTheme.displayStyle(10, color: tokens.primary),
                  ),
                ],
              ),
            )
          : Text(
              item.emoji,
              style: TextStyle(fontSize: item.fontSize),
            ),
    );
  }
}

class _RevealOptionBar extends StatelessWidget {
  const _RevealOptionBar({
    required this.letter,
    required this.text,
    required this.votes,
    required this.maxVotes,
    required this.isCorrect,
    required this.isMyPick,
  });

  final String letter;
  final String text;
  final int votes;
  final int maxVotes;
  final bool isCorrect;
  final bool isMyPick;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    final ratio = maxVotes == 0 ? 0.0 : (votes / maxVotes).clamp(0.0, 1.0);
    return PixelPanel(
      color: isCorrect ? tokens.success.withValues(alpha: 0.14) : tokens.surface,
      borderColor: isCorrect ? tokens.success : tokens.border,
      shadowOffset: const Offset(2, 2),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              PixelSpriteIcon(
                isCorrect ? PixelSprite.check : PixelSprite.scroll,
                size: 16,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$letter. $text${isMyPick ? ' (You)' : ''}',
                  style: PixelTheme.bodyStyle(
                    14,
                    color: isCorrect ? tokens.success : tokens.ink,
                    weight: isCorrect || isMyPick ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
              Text(
                '$votes',
                style: PixelTheme.displayStyle(12, color: tokens.ink),
              ),
            ],
          ),
          const SizedBox(height: 6),
          PixelProgressBar(
            value: ratio,
            fillColor: isCorrect ? tokens.success : tokens.primary,
            segments: 10,
          ),
        ],
      ),
    );
  }
}

class _StandingRow extends StatelessWidget {
  const _StandingRow({
    required this.rank,
    required this.player,
    required this.isMe,
  });

  final int rank;
  final LivePlayer player;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    final badgeColor = switch (rank) {
      1 => tokens.gold,
      2 => tokens.surfaceAlt,
      3 => tokens.flame,
      _ => tokens.surfaceAlt,
    };
    final badgeText = rank == 3 ? Colors.white : tokens.ink;

    return PixelPanel(
      color: isMe ? tokens.primary.withValues(alpha: 0.12) : tokens.surface,
      borderColor: isMe ? tokens.primary : tokens.border,
      shadowOffset: const Offset(2, 2),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: badgeColor,
              border: Border.all(color: tokens.border, width: 2),
            ),
            child: Text(
              '#$rank',
              style: PixelTheme.displayStyle(11, color: badgeText),
            ),
          ),
          const SizedBox(width: 10),
          PixelSpriteIcon(spriteForAvatarId(player.avatarId), size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              player.displayName,
              overflow: TextOverflow.ellipsis,
              style: PixelTheme.bodyStyle(14, color: tokens.ink, weight: FontWeight.w700),
            ),
          ),
          if (player.streak >= 2) ...[
            PixelBadge(
              compact: true,
              color: tokens.flame,
              textColor: Colors.white,
              leading: const PixelSpriteIcon(PixelSprite.flame, size: 12),
              label: '${player.streak}x',
            ),
            const SizedBox(width: 8),
          ],
          Text(
            '${player.score} pts',
            style: PixelTheme.displayStyle(13, color: tokens.primary),
          ),
        ],
      ),
    );
  }
}
