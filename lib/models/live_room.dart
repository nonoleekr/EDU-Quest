import '../widgets/pixel/pixel_sprites.dart';

enum LiveRoomStatus {
  lobby,
  countdown,
  question,
  reveal,
  leaderboard,
  podium,
  closed;

  static LiveRoomStatus fromWire(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'countdown':
        return LiveRoomStatus.countdown;
      case 'question':
        return LiveRoomStatus.question;
      case 'reveal':
        return LiveRoomStatus.reveal;
      case 'leaderboard':
        return LiveRoomStatus.leaderboard;
      case 'podium':
        return LiveRoomStatus.podium;
      case 'closed':
        return LiveRoomStatus.closed;
      case 'lobby':
      default:
        return LiveRoomStatus.lobby;
    }
  }
}

enum LiveSourceType {
  pack('pack'),
  aiParty('ai_party'),
  teacherQuiz('teacher_quiz'),
  playerWritten('player_written');

  const LiveSourceType(this.wireName);
  final String wireName;

  static LiveSourceType fromWire(String? raw) {
    for (final v in LiveSourceType.values) {
      if (v.wireName == raw) return v;
    }
    return LiveSourceType.pack;
  }
}

/// Curated 16-bit pixel avatar choices for Game Night players.
const List<String> partyAvatarIds = [
  'studentAvatar',
  'teacherAvatar',
  'crown',
  'flame',
  'shield',
  'trophy',
];

PixelSprite spriteForAvatarId(String avatarId) {
  switch (avatarId) {
    case 'teacherAvatar':
      return PixelSprite.teacherAvatarHead;
    case 'crown':
      return PixelSprite.crown;
    case 'flame':
      return PixelSprite.flame;
    case 'shield':
      return PixelSprite.shield;
    case 'trophy':
      return PixelSprite.trophy;
    case 'studentAvatar':
    default:
      return PixelSprite.studentAvatarHead;
  }
}

class LivePlayer {
  const LivePlayer({
    required this.userId,
    required this.displayName,
    required this.avatarId,
    this.score = 0,
    this.streak = 0,
    this.bestStreak = 0,
    this.correctCount = 0,
    this.totalResponseMs = 0,
    this.isReady = true,
    this.isHost = false,
  });

  final String userId;
  final String displayName;
  final String avatarId;
  final int score;
  final int streak;
  final int bestStreak;
  final int correctCount;
  final int totalResponseMs;
  final bool isReady;
  final bool isHost;

  factory LivePlayer.fromJson(Map<String, dynamic> json) => LivePlayer(
        userId: (json['user_id'] as String?) ?? '',
        displayName: (json['display_name'] as String?) ?? 'Player',
        avatarId: (json['avatar_id'] as String?) ?? 'studentAvatar',
        score: (json['score'] as num?)?.toInt() ?? 0,
        streak: (json['streak'] as num?)?.toInt() ?? 0,
        bestStreak: (json['best_streak'] as num?)?.toInt() ?? 0,
        correctCount: (json['correct_count'] as num?)?.toInt() ?? 0,
        totalResponseMs: (json['total_response_ms'] as num?)?.toInt() ?? 0,
        isReady: (json['is_ready'] as bool?) ?? true,
        isHost: (json['is_host'] as bool?) ?? false,
      );
}

class LiveQuestionPrompt {
  const LiveQuestionPrompt({
    required this.id,
    required this.category,
    required this.text,
    required this.options,
    this.isBoss = false,
  });

  final String id;
  final String category;
  final String text;
  final List<String> options;
  final bool isBoss;

  factory LiveQuestionPrompt.fromJson(Map<String, dynamic> json) =>
      LiveQuestionPrompt(
        id: (json['id'] as String?) ?? '',
        category: (json['category'] as String?) ?? 'Party',
        text: (json['text'] as String?) ?? '',
        options: List<String>.from(json['options'] as List? ?? const []),
        isBoss: (json['is_boss'] as bool?) ?? false,
      );
}

class LiveRevealData {
  const LiveRevealData({
    required this.correctIndex,
    required this.explanation,
    required this.optionCounts,
  });

  final int correctIndex;
  final String explanation;
  final List<int> optionCounts;

  factory LiveRevealData.fromJson(Map<String, dynamic> json) => LiveRevealData(
        correctIndex: (json['correct_index'] as num?)?.toInt() ?? 0,
        explanation: (json['explanation'] as String?) ?? '',
        optionCounts: [
          for (final item in (json['option_counts'] as List?) ?? const [0, 0, 0, 0])
            (item as num).toInt(),
        ],
      );
}

class LivePlayerAnswerView {
  const LivePlayerAnswerView({
    required this.selectedIndex,
    this.isCorrect,
    this.pointsEarned,
  });

  final int? selectedIndex;
  final bool? isCorrect;
  final int? pointsEarned;

  factory LivePlayerAnswerView.fromJson(Map<String, dynamic> json) =>
      LivePlayerAnswerView(
        selectedIndex: (json['selected_index'] as num?)?.toInt(),
        isCorrect: json['is_correct'] as bool?,
        pointsEarned: (json['points_earned'] as num?)?.toInt(),
      );
}

class LiveRoomState {
  const LiveRoomState({
    required this.id,
    required this.pin,
    required this.hostId,
    required this.title,
    required this.sourceType,
    required this.status,
    required this.currentIndex,
    required this.totalQuestions,
    this.questionStartedAt,
    this.timeLimitSec = 20,
    this.bossFinal2x = true,
    required this.serverNow,
    required this.players,
    this.answeredCount = 0,
    this.currentQuestion,
    this.revealData,
    this.myAnswer,
  });

  final String id;
  final String pin;
  final String hostId;
  final String title;
  final LiveSourceType sourceType;
  final LiveRoomStatus status;
  final int currentIndex;
  final int totalQuestions;
  final DateTime? questionStartedAt;
  final int timeLimitSec;
  final bool bossFinal2x;
  final DateTime serverNow;
  final List<LivePlayer> players;
  final int answeredCount;
  final LiveQuestionPrompt? currentQuestion;
  final LiveRevealData? revealData;
  final LivePlayerAnswerView? myAnswer;

  bool isUserHost(String userId) => hostId == userId;

  int remainingSecondsAt(DateTime now) {
    if (status != LiveRoomStatus.question || questionStartedAt == null) {
      return timeLimitSec;
    }
    final elapsedSec = now.difference(questionStartedAt!).inMilliseconds / 1000.0;
    final left = (timeLimitSec - elapsedSec).ceil();
    return left.clamp(0, timeLimitSec);
  }

  factory LiveRoomState.fromJson(Map<String, dynamic> json) {
    final rawQ = json['current_question'];
    final rawReveal = json['reveal_data'];
    final rawMyAnswer = json['my_answer'];
    return LiveRoomState(
      id: (json['id'] as String?) ?? '',
      pin: (json['pin'] as String?) ?? '',
      hostId: (json['host_id'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'Game Night',
      sourceType: LiveSourceType.fromWire(json['source_type'] as String?),
      status: LiveRoomStatus.fromWire(json['status'] as String?),
      currentIndex: (json['current_index'] as num?)?.toInt() ?? 0,
      totalQuestions: (json['total_questions'] as num?)?.toInt() ?? 0,
      questionStartedAt: json['question_started_at'] != null
          ? DateTime.tryParse(json['question_started_at'] as String)
          : null,
      timeLimitSec: (json['time_limit_sec'] as num?)?.toInt() ?? 20,
      bossFinal2x: (json['boss_final_2x'] as bool?) ?? true,
      serverNow: json['server_now'] != null
          ? DateTime.tryParse(json['server_now'] as String) ?? DateTime.now()
          : DateTime.now(),
      players: [
        for (final p in (json['players'] as List?) ?? const [])
          LivePlayer.fromJson(Map<String, dynamic>.from(p as Map)),
      ],
      answeredCount: (json['answered_count'] as num?)?.toInt() ?? 0,
      currentQuestion: rawQ is Map
          ? LiveQuestionPrompt.fromJson(Map<String, dynamic>.from(rawQ))
          : null,
      revealData: rawReveal is Map
          ? LiveRevealData.fromJson(Map<String, dynamic>.from(rawReveal))
          : null,
      myAnswer: rawMyAnswer is Map
          ? LivePlayerAnswerView.fromJson(Map<String, dynamic>.from(rawMyAnswer))
          : null,
    );
  }
}

class PartySuperlative {
  const PartySuperlative({
    required this.title,
    required this.winnerName,
    required this.detail,
    required this.sprite,
  });

  final String title;
  final String winnerName;
  final String detail;
  final PixelSprite sprite;
}
