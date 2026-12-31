import '../../models/question.dart';
import '../../models/study_guide.dart';

/// User-selectable AI engine mode. EduQuest never silently switches modes
/// when a provider fails or runs out of quota (fail closed).
enum AiMode {
  freePlan,
  byokGemini,
  byokOpenRouter,
  notebookLmImport,
}

/// Content generation mode shared across Study Forge and Game Night.
enum GenerationMode {
  studyPack('study_pack'),
  partyDeck('party_deck');

  const GenerationMode(this.wireName);
  final String wireName;
}

enum PartyDifficulty { easy, medium, hard, mixed }

enum AiErrorCode {
  unauthorized,
  rateLimited,
  quotaExhausted,
  freePlanDisabled,
  inputTooLarge,
  timeout,
  network,
  invalidResponse,
  cancelled,
  demoModeRequiresCloud,
  notConfigured,
}

class AiGenerationException implements Exception {
  const AiGenerationException({
    required this.code,
    required this.message,
    this.canSwitchToByok = false,
    this.retryable = false,
    this.statusCode,
  });

  final AiErrorCode code;
  final String message;
  final bool canSwitchToByok;
  final bool retryable;
  final int? statusCode;

  @override
  String toString() => 'AiGenerationException($code): $message';
}

class StudyPackRequest {
  StudyPackRequest({
    required this.sourceText,
    this.sourceLabel = 'Pasted notes',
    int questionCount = 5,
    this.existingQuestions = const [],
    this.mode = GenerationMode.studyPack,
    this.difficulty = PartyDifficulty.mixed,
  }) : questionCount = questionCount.clamp(3, 15);

  final String sourceText;
  final String sourceLabel;
  final int questionCount;
  final List<Question> existingQuestions;
  final GenerationMode mode;
  final PartyDifficulty difficulty;
}

/// Summary shown to the user before sending study material to any AI provider.
class PreSendPreview {
  const PreSendPreview({
    required this.charCount,
    required this.maxChars,
    required this.sourceLabel,
    required this.providerName,
    required this.providerMode,
    required this.privacyNotice,
  });

  final int charCount;
  final int maxChars;
  final String sourceLabel;
  final String providerName;
  final String providerMode;
  final String privacyNotice;

  bool get exceedsLimit => charCount > maxChars;
}

class AiQuotaStatus {
  const AiQuotaStatus({
    required this.freePlanEnabled,
    required this.perUserDailyLimit,
    required this.usedToday,
    required this.remainingToday,
    required this.maxInputChars,
    required this.globalAvailable,
  });

  final bool freePlanEnabled;
  final int perUserDailyLimit;
  final int usedToday;
  final int remainingToday;
  final int maxInputChars;
  final bool globalAvailable;

  bool get canGenerate => freePlanEnabled && globalAvailable && remainingToday > 0;

  factory AiQuotaStatus.disabled({int maxInputChars = 15000}) => AiQuotaStatus(
        freePlanEnabled: false,
        perUserDailyLimit: 0,
        usedToday: 0,
        remainingToday: 0,
        maxInputChars: maxInputChars,
        globalAvailable: false,
      );

  factory AiQuotaStatus.fromJson(Map<String, dynamic> json) => AiQuotaStatus(
        freePlanEnabled: (json['free_plan_enabled'] as bool?) ?? false,
        perUserDailyLimit: (json['per_user_daily_limit'] as num?)?.toInt() ?? 0,
        usedToday: (json['used_today'] as num?)?.toInt() ?? 0,
        remainingToday: (json['remaining_today'] as num?)?.toInt() ?? 0,
        maxInputChars: (json['max_input_chars'] as num?)?.toInt() ?? 15000,
        globalAvailable: (json['global_available'] as bool?) ?? false,
      );
}

/// Uniform interface for EduQuest AI study-pack providers (Free Plan, BYOK,
/// and future Phase-2 adapters).
abstract class AiProviderAdapter {
  String get providerMode;
  String get displayName;
  int get maxInputChars;
  String get privacyNotice;

  Future<StudyPackDraft> generateStudyPack(StudyPackRequest request);

  /// Lightweight, zero-token-cost connectivity check for validating a BYOK key.
  Future<bool> testConnection();
}
