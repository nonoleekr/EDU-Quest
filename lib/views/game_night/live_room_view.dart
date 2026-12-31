import 'dart:async';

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

class _LiveRoomViewState extends ConsumerState<LiveRoomView> {
  static const _emoteLabels = ['GG!', 'HYPE!', 'BRAIN!', 'BOSS!'];

  late LiveRoomState _room = widget.initialRoom;
  StreamSubscription<LiveRoomState>? _roomSub;
  StreamSubscription<LiveEmoteEvent>? _emoteSub;
  Timer? _tickTimer;
  Timer? _countdownTimer;

  int _countdownNumber = 3;
  int _remainingSec = 20;
  bool _busy = false;
  String? _error;
  LiveEmoteEvent? _latestEmote;

  bool get _isHost => _room.isUserHost(widget.currentUserId);

  @override
  void initState() {
    super.initState();
    _remainingSec = _room.remainingSecondsAt(DateTime.now());
    final repo = ref.read(liveRoomRepositoryProvider);
    _roomSub = repo
        .watchRoom(roomId: _room.id, userId: widget.currentUserId)
        .listen(_onRoomUpdate);
    _emoteSub = repo.watchEmotes(_room.id).listen((event) {
      if (!mounted) return;
      setState(() => _latestEmote = event);
    });
    _tickTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;
      if (_room.status == LiveRoomStatus.question) {
        final left = _room.remainingSecondsAt(DateTime.now());
        if (left != _remainingSec) {
          setState(() => _remainingSec = left);
        }
        if (left == 0 && _isHost && !_busy) {
          _advanceTo(LiveRoomStatus.reveal);
        }
      }
    });
  }

  @override
  void dispose() {
    _roomSub?.cancel();
    _emoteSub?.cancel();
    _tickTimer?.cancel();
    _countdownTimer?.cancel();
    super.dispose();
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

  Future<void> _claimHost() async {
    setState(() => _busy = true);
    try {
      final updated = await ref.read(liveRoomRepositoryProvider).claimHost(
            roomId: _room.id,
            userId: widget.currentUserId,
          );
      if (mounted) {
        setState(() {
          _busy = false;
          _room = updated;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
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
      body: PixelResponsiveContainer(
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
            if (_latestEmote != null) ...[
              PixelPanel(
                color: tokens.surfaceAlt,
                shadowOffset: Offset.zero,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    const PixelSpriteIcon(PixelSprite.spark, size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${_latestEmote!.senderName}: ${_latestEmote!.label}',
                        style: PixelTheme.displayStyle(11, color: tokens.primary),
                      ),
                    ),
                  ],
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
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Waiting for host to start the match...',
                  style: PixelTheme.bodyStyle(13, color: tokens.ink, weight: FontWeight.w600),
                ),
                PixelButton(
                  key: const Key('live_claim_host_button'),
                  label: 'Claim Host',
                  compact: true,
                  variant: PixelButtonVariant.outline,
                  onPressed: _busy ? null : _claimHost,
                ),
              ],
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

    return Column(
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
            padding: const EdgeInsets.only(bottom: 10),
            child: Semantics(
              button: true,
              enabled: !locked,
              child: PixelPanel(
                key: Key('live_option_$i'),
                onTap: locked || _busy ? null : () => _submitAnswer(i),
                color: mySelected == i
                    ? tokens.primary.withValues(alpha: 0.16)
                    : tokens.surface,
                borderColor: mySelected == i ? tokens.primary : tokens.border,
                shadowOffset: mySelected == i ? const Offset(2, 2) : const Offset(4, 4),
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
                          color: mySelected == i ? tokens.primary : tokens.surfaceAlt,
                          border: Border.all(color: tokens.border, width: 2),
                        ),
                        child: Text(
                          String.fromCharCode(65 + i),
                          style: PixelTheme.displayStyle(
                            12,
                            color: mySelected == i ? tokens.onPrimary : tokens.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          q.options[i],
                          style: PixelTheme.bodyStyle(
                            15,
                            color: tokens.ink,
                            weight: mySelected == i ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (locked)
          PixelPanel(
            color: tokens.surfaceAlt,
            shadowOffset: Offset.zero,
            padding: const EdgeInsets.all(12),
            child: Text(
              'Answer locked in! Waiting for reveal...',
              textAlign: TextAlign.center,
              style: PixelTheme.displayStyle(12, color: tokens.primary),
            ),
          ),
        if (_isHost) ...[
          const SizedBox(height: 12),
          PixelButton(
            key: const Key('live_reveal_button'),
            label: 'Reveal Answer',
            variant: PixelButtonVariant.gold,
            isLoading: _busy,
            expand: true,
            onPressed: _busy ? null : () => _advanceTo(LiveRoomStatus.reveal),
          ),
        ],
      ],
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
        for (final label in _emoteLabels)
          PixelButton(
            label: label,
            compact: true,
            variant: PixelButtonVariant.outline,
            onPressed: () => ref.read(liveRoomRepositoryProvider).sendEmote(
                  roomId: _room.id,
                  senderName: widget.currentDisplayName,
                  label: label,
                ),
          ),
      ],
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
