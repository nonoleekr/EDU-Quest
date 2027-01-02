import 'dart:async';
import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/live_room.dart';
import '../../models/question.dart';
import '../../services/party_scoring_service.dart';

class LiveEmoteEvent {
  const LiveEmoteEvent({
    required this.senderName,
    required this.label,
    required this.timestamp,
  });

  final String senderName;
  final String label;
  final DateTime timestamp;
}

abstract class LiveRoomRepository {
  bool get supportsLocalBots => false;

  Future<LiveRoomState> createRoom({
    required String hostUserId,
    required String hostDisplayName,
    required String hostAvatarId,
    required String title,
    required LiveSourceType sourceType,
    required List<Question> questions,
    int timeLimitSec = 20,
    bool bossFinal2x = true,
    String? discordInstanceId,
  });

  Future<LiveRoomState> joinRoomByPin({
    required String userId,
    required String pin,
    required String displayName,
    required String avatarId,
  });

  Future<LiveRoomState> fetchRoomState({
    required String roomId,
    required String userId,
  });

  Future<LiveRoomState> advanceRoom({
    required String roomId,
    required String userId,
    required LiveRoomStatus nextStatus,
  });

  Future<void> submitAnswer({
    required String roomId,
    required String userId,
    required int questionIndex,
    required int? selectedIndex,
  });

  Future<LiveRoomState> transferHost({
    required String roomId,
    required String currentHostUserId,
    required String newHostUserId,
  });

  /// Optional local-only helper to add an AI bot player for solo playtesting.
  Future<LiveRoomState?> addLocalBot({required String roomId}) async => null;

  Stream<LiveRoomState> watchRoom({
    required String roomId,
    required String userId,
  });

  Stream<LiveEmoteEvent> watchEmotes(String roomId);

  Future<void> sendEmote({
    required String roomId,
    required String senderName,
    required String label,
  });
}

class _LocalRoomRecord {
  _LocalRoomRecord({
    required this.id,
    required this.pin,
    required this.hostId,
    required this.title,
    required this.sourceType,
    required this.questions,
    required this.timeLimitSec,
    required this.bossFinal2x,
  });

  final String id;
  final String pin;
  String hostId;
  final String title;
  final LiveSourceType sourceType;
  final List<Question> questions;
  final int timeLimitSec;
  final bool bossFinal2x;

  LiveRoomStatus status = LiveRoomStatus.lobby;
  int currentIndex = 0;
  DateTime? questionStartedAt;

  final Map<String, _LocalPlayerRecord> players = {};
  final Map<int, Map<String, _LocalAnswerRecord>> answersByQuestion = {};
  final StreamController<void> updates = StreamController<void>.broadcast();
  final StreamController<LiveEmoteEvent> emotes =
      StreamController<LiveEmoteEvent>.broadcast();
}

class _LocalPlayerRecord {
  _LocalPlayerRecord({
    required this.userId,
    required this.displayName,
    required this.avatarId,
    this.isBot = false,
  });

  final String userId;
  String displayName;
  String avatarId;
  final bool isBot;
  int score = 0;
  int streak = 0;
  int bestStreak = 0;
  int correctCount = 0;
  int totalResponseMs = 0;
  bool isReady = true;
}

class _LocalAnswerRecord {
  _LocalAnswerRecord({
    required this.selectedIndex,
    required this.responseMs,
    required this.isCorrect,
    required this.pointsEarned,
  });

  final int? selectedIndex;
  final int responseMs;
  final bool isCorrect;
  final int pointsEarned;
}

/// Full in-memory Game Night room engine for Local Demo Mode, offline playtests,
/// and deterministic widget tests. Mirrors `007_live_game_night.sql` rules.
class LocalLiveRoomRepository extends LiveRoomRepository {
  LocalLiveRoomRepository({Random? random}) : _random = random ?? Random();

  static const _pinAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static const _botNames = ['PixelFox', 'ByteKnight', 'Quizzler', 'NasiBot', 'RetroCat'];

  final Random _random;
  final Map<String, _LocalRoomRecord> _roomsById = {};
  final Map<String, _LocalRoomRecord> _roomsByPin = {};

  @override
  bool get supportsLocalBots => true;

  String _nextPin() {
    for (var attempt = 0; attempt < 100; attempt++) {
      final pin = List.generate(
        6,
        (_) => _pinAlphabet[_random.nextInt(_pinAlphabet.length)],
      ).join();
      if (!_roomsByPin.containsKey(pin)) return pin;
    }
    throw StateError('Could not allocate room PIN');
  }

  @override
  Future<LiveRoomState> createRoom({
    required String hostUserId,
    required String hostDisplayName,
    required String hostAvatarId,
    required String title,
    required LiveSourceType sourceType,
    required List<Question> questions,
    int timeLimitSec = 20,
    bool bossFinal2x = true,
    String? discordInstanceId,
  }) async {
    if (questions.isEmpty) {
      throw const FormatException('Room must contain at least 1 question.');
    }

    final id = 'room-${DateTime.now().microsecondsSinceEpoch}-${_roomsById.length}';
    final pin = _nextPin();
    final room = _LocalRoomRecord(
      id: id,
      pin: pin,
      hostId: hostUserId,
      title: title.trim().isEmpty ? 'Game Night' : title.trim(),
      sourceType: sourceType,
      questions: List<Question>.from(questions),
      timeLimitSec: timeLimitSec.clamp(5, 60),
      bossFinal2x: bossFinal2x,
    );
    room.players[hostUserId] = _LocalPlayerRecord(
      userId: hostUserId,
      displayName: hostDisplayName.trim().isEmpty ? 'Host' : hostDisplayName.trim(),
      avatarId: hostAvatarId,
    );

    _roomsById[id] = room;
    _roomsByPin[pin] = room;
    return _snapshot(room, hostUserId);
  }

  @override
  Future<LiveRoomState> joinRoomByPin({
    required String userId,
    required String pin,
    required String displayName,
    required String avatarId,
  }) async {
    final normalizedPin = pin.trim().toUpperCase();
    final room = _roomsByPin[normalizedPin];
    if (room == null || room.status == LiveRoomStatus.closed) {
      throw const FormatException('No active Game Night room found for that PIN.');
    }

    final existing = room.players[userId];
    if (existing == null) {
      if (room.players.length >= 16) {
        throw const FormatException('This Game Night room is full (max 16 players).');
      }
      room.players[userId] = _LocalPlayerRecord(
        userId: userId,
        displayName: displayName.trim().isEmpty ? 'Player' : displayName.trim(),
        avatarId: avatarId,
      );
    } else if (room.status == LiveRoomStatus.lobby) {
      existing.displayName =
          displayName.trim().isEmpty ? existing.displayName : displayName.trim();
      existing.avatarId = avatarId;
    }

    room.updates.add(null);
    return _snapshot(room, userId);
  }

  @override
  Future<LiveRoomState> fetchRoomState({
    required String roomId,
    required String userId,
  }) async {
    final room = _requireRoom(roomId);
    if (!room.players.containsKey(userId)) {
      throw StateError('Join this room before reading its state.');
    }
    return _snapshot(room, userId);
  }

  @override
  Future<LiveRoomState> advanceRoom({
    required String roomId,
    required String userId,
    required LiveRoomStatus nextStatus,
  }) async {
    final room = _requireRoom(roomId);
    if (room.hostId != userId) {
      throw StateError('Only the room host can advance the match.');
    }

    if (nextStatus == LiveRoomStatus.closed) {
      room.status = LiveRoomStatus.closed;
    } else if (nextStatus == LiveRoomStatus.countdown &&
        room.status == LiveRoomStatus.lobby) {
      room.status = LiveRoomStatus.countdown;
      room.currentIndex = 0;
      room.questionStartedAt = null;
    } else if (nextStatus == LiveRoomStatus.question &&
        (room.status == LiveRoomStatus.lobby ||
            room.status == LiveRoomStatus.countdown)) {
      room.status = LiveRoomStatus.question;
      room.currentIndex = 0;
      room.questionStartedAt = DateTime.now();
      _simulateBotAnswers(room);
    } else if (nextStatus == LiveRoomStatus.reveal &&
        room.status == LiveRoomStatus.question) {
      room.status = LiveRoomStatus.reveal;
    } else if (nextStatus == LiveRoomStatus.leaderboard &&
        room.status == LiveRoomStatus.reveal) {
      room.status = LiveRoomStatus.leaderboard;
    } else if (nextStatus == LiveRoomStatus.question &&
        room.status == LiveRoomStatus.leaderboard) {
      if (room.currentIndex + 1 < room.questions.length) {
        room.status = LiveRoomStatus.question;
        room.currentIndex += 1;
        room.questionStartedAt = DateTime.now();
        _simulateBotAnswers(room);
      } else {
        room.status = LiveRoomStatus.podium;
      }
    } else if (nextStatus == LiveRoomStatus.podium &&
        (room.status == LiveRoomStatus.reveal ||
            room.status == LiveRoomStatus.leaderboard)) {
      room.status = LiveRoomStatus.podium;
    } else if (nextStatus == LiveRoomStatus.lobby &&
        room.status == LiveRoomStatus.podium) {
      room.answersByQuestion.clear();
      for (final p in room.players.values) {
        p.score = 0;
        p.streak = 0;
        p.bestStreak = 0;
        p.correctCount = 0;
        p.totalResponseMs = 0;
      }
      room.status = LiveRoomStatus.lobby;
      room.currentIndex = 0;
      room.questionStartedAt = null;
    } else {
      throw StateError('Invalid room transition from ${room.status} to $nextStatus');
    }

    room.updates.add(null);
    return _snapshot(room, userId);
  }

  @override
  Future<void> submitAnswer({
    required String roomId,
    required String userId,
    required int questionIndex,
    required int? selectedIndex,
  }) async {
    final room = _requireRoom(roomId);
    if (room.status != LiveRoomStatus.question || room.currentIndex != questionIndex) {
      return;
    }
    final player = room.players[userId];
    if (player == null) return;

    final qAnswers = room.answersByQuestion.putIfAbsent(questionIndex, () => {});
    if (qAnswers.containsKey(userId)) return;

    final q = room.questions[questionIndex];
    final isCorrect = selectedIndex != null && q.isCorrect(selectedIndex);
    final limitMs = room.timeLimitSec * 1000;
    final elapsedMs = room.questionStartedAt == null
        ? limitMs ~/ 2
        : DateTime.now()
            .difference(room.questionStartedAt!)
            .inMilliseconds
            .clamp(0, limitMs);
    final isBoss = room.bossFinal2x && questionIndex == room.questions.length - 1;
    final nextStreak = isCorrect ? player.streak + 1 : 0;
    final points = PartyScoringService.calculatePoints(
      isCorrect: isCorrect,
      responseMs: elapsedMs,
      timeLimitSec: room.timeLimitSec,
      nextStreak: nextStreak,
      isBossQuestion: isBoss,
    );

    qAnswers[userId] = _LocalAnswerRecord(
      selectedIndex: selectedIndex,
      responseMs: elapsedMs,
      isCorrect: isCorrect,
      pointsEarned: points,
    );

    player.score += points;
    player.streak = nextStreak;
    if (nextStreak > player.bestStreak) player.bestStreak = nextStreak;
    if (isCorrect) player.correctCount += 1;
    player.totalResponseMs += elapsedMs;

    room.updates.add(null);
  }

  @override
  Future<LiveRoomState> transferHost({
    required String roomId,
    required String currentHostUserId,
    required String newHostUserId,
  }) async {
    final room = _requireRoom(roomId);
    if (room.status == LiveRoomStatus.closed) {
      throw StateError('Room is closed.');
    }
    if (room.hostId != currentHostUserId) {
      throw StateError('Only the current host can transfer host permissions.');
    }
    if (!room.players.containsKey(newHostUserId)) {
      throw StateError('Selected player is not in this room.');
    }
    room.hostId = newHostUserId;
    room.updates.add(null);
    return _snapshot(room, currentHostUserId);
  }

  @override
  Future<LiveRoomState?> addLocalBot({required String roomId}) async {
    final room = _requireRoom(roomId);
    if (room.players.length >= 16) return null;
    final botIdx = room.players.values.where((p) => p.isBot).length;
    final botId = 'bot-${botIdx + 1}';
    final name = _botNames[botIdx % _botNames.length];
    final avatar = partyAvatarIds[(botIdx + 1) % partyAvatarIds.length];
    room.players[botId] = _LocalPlayerRecord(
      userId: botId,
      displayName: '$name (Bot)',
      avatarId: avatar,
      isBot: true,
    );
    room.updates.add(null);
    return _snapshot(room, room.hostId);
  }

  void _simulateBotAnswers(_LocalRoomRecord room) {
    final qIdx = room.currentIndex;
    final q = room.questions[qIdx];
    final qAnswers = room.answersByQuestion.putIfAbsent(qIdx, () => {});
    final isBoss = room.bossFinal2x && qIdx == room.questions.length - 1;

    for (final p in room.players.values) {
      if (!p.isBot || qAnswers.containsKey(p.userId)) continue;
      // Bots answer correctly ~65% of the time with varied response times.
      final guessRight = _random.nextDouble() < 0.65;
      final selected =
          guessRight ? q.correctIndex : ((q.correctIndex + 1 + _random.nextInt(3)) % 4);
      final responseMs = 2500 + _random.nextInt((room.timeLimitSec * 650).clamp(1000, 15000));
      final nextStreak = guessRight ? p.streak + 1 : 0;
      final points = PartyScoringService.calculatePoints(
        isCorrect: guessRight,
        responseMs: responseMs,
        timeLimitSec: room.timeLimitSec,
        nextStreak: nextStreak,
        isBossQuestion: isBoss,
      );
      qAnswers[p.userId] = _LocalAnswerRecord(
        selectedIndex: selected,
        responseMs: responseMs,
        isCorrect: guessRight,
        pointsEarned: points,
      );
      p.score += points;
      p.streak = nextStreak;
      if (nextStreak > p.bestStreak) p.bestStreak = nextStreak;
      if (guessRight) p.correctCount += 1;
      p.totalResponseMs += responseMs;
    }
  }

  @override
  Stream<LiveRoomState> watchRoom({
    required String roomId,
    required String userId,
  }) {
    final room = _requireRoom(roomId);
    return room.updates.stream.map((_) => _snapshot(room, userId));
  }

  @override
  Stream<LiveEmoteEvent> watchEmotes(String roomId) {
    final room = _roomsById[roomId];
    return room?.emotes.stream ?? const Stream.empty();
  }

  @override
  Future<void> sendEmote({
    required String roomId,
    required String senderName,
    required String label,
  }) async {
    final room = _roomsById[roomId];
    if (room == null) return;
    room.emotes.add(
      LiveEmoteEvent(
        senderName: senderName,
        label: label,
        timestamp: DateTime.now(),
      ),
    );
  }

  _LocalRoomRecord _requireRoom(String roomId) {
    final room = _roomsById[roomId];
    if (room == null) throw StateError('Room not found');
    return room;
  }

  LiveRoomState _snapshot(_LocalRoomRecord room, String viewerUserId) {
    final sortedPlayers = room.players.values.toList()
      ..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        if (byScore != 0) return byScore;
        final byCorrect = b.correctCount.compareTo(a.correctCount);
        if (byCorrect != 0) return byCorrect;
        return a.totalResponseMs.compareTo(b.totalResponseMs);
      });

    final players = [
      for (final p in sortedPlayers)
        LivePlayer(
          userId: p.userId,
          displayName: p.displayName,
          avatarId: p.avatarId,
          score: p.score,
          streak: p.streak,
          bestStreak: p.bestStreak,
          correctCount: p.correctCount,
          totalResponseMs: p.totalResponseMs,
          isReady: p.isReady,
          isHost: p.userId == room.hostId,
        ),
    ];

    final hasValidQ = room.currentIndex >= 0 && room.currentIndex < room.questions.length;
    LiveQuestionPrompt? currentQ;
    LiveRevealData? reveal;
    LivePlayerAnswerView? myAnswer;
    var answeredCount = 0;

    if (hasValidQ) {
      final q = room.questions[room.currentIndex];
      final qAnswers = room.answersByQuestion[room.currentIndex] ?? const {};
      answeredCount = qAnswers.length;
      final mine = qAnswers[viewerUserId];
      final showAnswerTruth = room.status == LiveRoomStatus.reveal ||
          room.status == LiveRoomStatus.leaderboard ||
          room.status == LiveRoomStatus.podium;

      if (mine != null) {
        myAnswer = LivePlayerAnswerView(
          selectedIndex: mine.selectedIndex,
          isCorrect: showAnswerTruth ? mine.isCorrect : null,
          pointsEarned: showAnswerTruth ? mine.pointsEarned : null,
        );
      }

      if (room.status == LiveRoomStatus.question ||
          room.status == LiveRoomStatus.reveal ||
          room.status == LiveRoomStatus.leaderboard) {
        currentQ = LiveQuestionPrompt(
          id: q.id,
          category: q.category,
          text: q.text,
          options: q.options,
          isBoss: room.bossFinal2x && room.currentIndex == room.questions.length - 1,
        );
      }

      if (showAnswerTruth) {
        final counts = [0, 0, 0, 0];
        for (final a in qAnswers.values) {
          final sel = a.selectedIndex;
          if (sel != null && sel >= 0 && sel < 4) counts[sel] += 1;
        }
        reveal = LiveRevealData(
          correctIndex: q.correctIndex,
          explanation: q.explanation,
          optionCounts: counts,
        );
      }
    }

    return LiveRoomState(
      id: room.id,
      pin: room.pin,
      hostId: room.hostId,
      title: room.title,
      sourceType: room.sourceType,
      status: room.status,
      currentIndex: room.currentIndex,
      totalQuestions: room.questions.length,
      questionStartedAt: room.questionStartedAt,
      timeLimitSec: room.timeLimitSec,
      bossFinal2x: room.bossFinal2x,
      serverNow: DateTime.now(),
      players: players,
      answeredCount: answeredCount,
      currentQuestion: currentQ,
      revealData: reveal,
      myAnswer: myAnswer,
    );
  }
}

/// Cloud-backed Game Night repository using authoritative Postgres RPCs
/// (`007_live_game_night.sql`) and Supabase Realtime Broadcast sync.
class SupabaseLiveRoomRepository extends LiveRoomRepository {
  SupabaseLiveRoomRepository(this._client);

  final SupabaseClient _client;
  final Map<String, RealtimeChannel> _channels = {};
  final Map<String, Set<void Function()>> _roomSyncCallbacks = {};
  final Map<String, StreamController<LiveEmoteEvent>> _emoteControllers = {};

  RealtimeChannel _ensureChannel(String roomId) {
    return _channels.putIfAbsent(roomId, () {
      final channel = _client.channel('live_room:$roomId');
      channel
          .onBroadcast(
            event: 'room_sync',
            callback: (_) {
              final callbacks = _roomSyncCallbacks[roomId];
              if (callbacks == null) return;
              for (final cb in List<void Function()>.from(callbacks)) {
                cb();
              }
            },
          )
          .onBroadcast(
            event: 'emote',
            callback: (payload) {
              final emoteCtrl = _emoteControllers[roomId];
              if (emoteCtrl != null && !emoteCtrl.isClosed) {
                emoteCtrl.add(
                  LiveEmoteEvent(
                    senderName: (payload['sender'] as String?) ?? 'Player',
                    label: (payload['label'] as String?) ?? 'GG!',
                    timestamp: DateTime.now(),
                  ),
                );
              }
            },
          )
          .subscribe();
      return channel;
    });
  }

  Future<void> _broadcastSync(String roomId) async {
    try {
      final channel = _ensureChannel(roomId);
      await channel.sendBroadcastMessage(
        event: 'room_sync',
        payload: {'ts': DateTime.now().toUtc().toIso8601String()},
      );
    } catch (_) {
      // Realtime broadcast is an optimization; RPC state remains authoritative.
    }
  }

  @override
  Future<LiveRoomState> createRoom({
    required String hostUserId,
    required String hostDisplayName,
    required String hostAvatarId,
    required String title,
    required LiveSourceType sourceType,
    required List<Question> questions,
    int timeLimitSec = 20,
    bool bossFinal2x = true,
    String? discordInstanceId,
  }) async {
    final payload = [
      for (var i = 0; i < questions.length; i++)
        {
          'id': questions[i].id.isEmpty ? 'lq-$i' : questions[i].id,
          'category': questions[i].category,
          'text': questions[i].text,
          'options': questions[i].options,
          'correct_index': questions[i].correctIndex,
          'explanation': questions[i].explanation,
        },
    ];
    final raw = await _client.rpc(
      'create_live_room',
      params: {
        'p_title': title,
        'p_source_type': sourceType.wireName,
        'p_questions': payload,
        'p_time_limit_sec': timeLimitSec,
        'p_boss_final_2x': bossFinal2x,
        'p_display_name': hostDisplayName,
        'p_avatar_id': hostAvatarId,
        'p_discord_instance_id': discordInstanceId,
      },
    );
    return LiveRoomState.fromJson(Map<String, dynamic>.from(raw as Map));
  }

  @override
  Future<LiveRoomState> joinRoomByPin({
    required String userId,
    required String pin,
    required String displayName,
    required String avatarId,
  }) async {
    final raw = await _client.rpc(
      'join_live_room',
      params: {
        'p_pin': pin.trim().toUpperCase(),
        'p_display_name': displayName,
        'p_avatar_id': avatarId,
      },
    );
    final state = LiveRoomState.fromJson(Map<String, dynamic>.from(raw as Map));
    await _broadcastSync(state.id);
    return state;
  }

  @override
  Future<LiveRoomState> fetchRoomState({
    required String roomId,
    required String userId,
  }) async {
    final raw = await _client.rpc(
      'get_live_room_state',
      params: {'p_room_id': roomId},
    );
    return LiveRoomState.fromJson(Map<String, dynamic>.from(raw as Map));
  }

  @override
  Future<LiveRoomState> advanceRoom({
    required String roomId,
    required String userId,
    required LiveRoomStatus nextStatus,
  }) async {
    final raw = await _client.rpc(
      'advance_live_room',
      params: {
        'p_room_id': roomId,
        'p_next_status': nextStatus.name,
      },
    );
    final state = LiveRoomState.fromJson(Map<String, dynamic>.from(raw as Map));
    await _broadcastSync(roomId);
    return state;
  }

  @override
  Future<void> submitAnswer({
    required String roomId,
    required String userId,
    required int questionIndex,
    required int? selectedIndex,
  }) async {
    await _client.rpc(
      'submit_live_answer',
      params: {
        'p_room_id': roomId,
        'p_question_index': questionIndex,
        'p_selected_index': selectedIndex,
      },
    );
    await _broadcastSync(roomId);
  }

  @override
  Future<LiveRoomState> transferHost({
    required String roomId,
    required String currentHostUserId,
    required String newHostUserId,
  }) async {
    final raw = await _client.rpc(
      'transfer_live_host',
      params: {
        'p_room_id': roomId,
        'p_new_host_id': newHostUserId,
      },
    );
    final state = LiveRoomState.fromJson(Map<String, dynamic>.from(raw as Map));
    await _broadcastSync(roomId);
    return state;
  }

  @override
  Stream<LiveRoomState> watchRoom({
    required String roomId,
    required String userId,
  }) {
    late final StreamController<LiveRoomState> controller;
    Timer? fallbackPoll;

    Future<void> refresh() async {
      if (controller.isClosed) return;
      try {
        final state = await fetchRoomState(roomId: roomId, userId: userId);
        if (!controller.isClosed) controller.add(state);
      } catch (_) {
        // Keep stream resilient across transient hiccups.
      }
    }

    void onSync() {
      unawaited(refresh());
    }

    controller = StreamController<LiveRoomState>(
      onListen: () {
        _roomSyncCallbacks.putIfAbsent(roomId, () => <void Function()>{}).add(onSync);
        _ensureChannel(roomId);

        // Low-frequency fallback heartbeat ensures reconnect consistency.
        fallbackPoll = Timer.periodic(const Duration(seconds: 4), (_) => refresh());
      },
      onCancel: () {
        fallbackPoll?.cancel();
        final callbacks = _roomSyncCallbacks[roomId];
        callbacks?.remove(onSync);
        if (callbacks == null || callbacks.isEmpty) {
          _roomSyncCallbacks.remove(roomId);
          final channel = _channels.remove(roomId);
          if (channel != null) {
            _client.removeChannel(channel);
          }
        }
      },
    );

    return controller.stream;
  }

  @override
  Stream<LiveEmoteEvent> watchEmotes(String roomId) {
    return _emoteControllers
        .putIfAbsent(roomId, () => StreamController<LiveEmoteEvent>.broadcast())
        .stream;
  }

  @override
  Future<void> sendEmote({
    required String roomId,
    required String senderName,
    required String label,
  }) async {
    // Emit immediately for the sender (Supabase Broadcast defaults to self:false,
    // so peers receive it via Realtime while the clicker sees instant feedback).
    final emoteCtrl = _emoteControllers[roomId];
    if (emoteCtrl != null && !emoteCtrl.isClosed) {
      emoteCtrl.add(
        LiveEmoteEvent(
          senderName: senderName,
          label: label,
          timestamp: DateTime.now(),
        ),
      );
    }
    try {
      final channel = _ensureChannel(roomId);
      await channel.sendBroadcastMessage(
        event: 'emote',
        payload: {'sender': senderName, 'label': label},
      );
    } catch (_) {
      // Non-fatal: local burst already fired for sender.
    }
  }
}
