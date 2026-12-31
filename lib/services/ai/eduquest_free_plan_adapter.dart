import 'dart:async';
import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/study_guide.dart';
import '../notebooklm_import_service.dart';
import '../study_pack_parser.dart';
import 'ai_prompt_builder.dart';
import 'ai_provider_adapter.dart';

class EdgeFunctionReply {
  const EdgeFunctionReply({required this.status, required this.data});

  final int status;
  final dynamic data;
}

typedef EdgeFunctionInvoker = Future<EdgeFunctionReply> Function(
  String functionName,
  Map<String, dynamic> body,
);

typedef QuotaStatusFetcher = Future<Map<String, dynamic>?> Function();

/// Adapter for the rate-limited EduQuest Free Plan backed by the
/// `ai-study-generate` Supabase Edge Function and atomic Postgres quota RPCs.
///
/// Fails closed on quota exhaustion or kill-switch disablement — never
/// silently switches to a user's BYOK key.
class EduQuestFreePlanAdapter implements AiProviderAdapter {
  EduQuestFreePlanAdapter({
    required this.invokeEdgeFunction,
    required this.fetchQuotaRpc,
    this.timeout = AiPromptBuilder.defaultTimeout,
    this.retryDelay = const Duration(milliseconds: 250),
  });

  factory EduQuestFreePlanAdapter.fromSupabase(
    SupabaseClient client, {
    Duration timeout = AiPromptBuilder.defaultTimeout,
    Duration retryDelay = const Duration(milliseconds: 250),
  }) {
    return EduQuestFreePlanAdapter(
      timeout: timeout,
      retryDelay: retryDelay,
      invokeEdgeFunction: (functionName, body) async {
        try {
          final response = await client.functions.invoke(
            functionName,
            body: body,
          );
          return EdgeFunctionReply(status: response.status, data: response.data);
        } on FunctionException catch (e) {
          return EdgeFunctionReply(status: e.status, data: e.details);
        }
      },
      fetchQuotaRpc: () async {
        final raw = await client.rpc('get_ai_quota_status');
        if (raw is Map) return Map<String, dynamic>.from(raw);
        return null;
      },
    );
  }

  static const String functionName = 'ai-study-generate';

  final EdgeFunctionInvoker invokeEdgeFunction;
  final QuotaStatusFetcher fetchQuotaRpc;
  final Duration timeout;
  final Duration retryDelay;

  int? _lastRemainingToday;
  int? get lastRemainingToday => _lastRemainingToday;

  @override
  String get providerMode => StudyProviderMode.freePlan;

  @override
  String get displayName => 'EduQuest Free Plan (Gemini 2.5 Flash-Lite)';

  @override
  int get maxInputChars => NotebookLmImportService.freePlanMaxSourceChars;

  @override
  String get privacyNotice =>
      'Your text is sent to EduQuest\'s Supabase server to generate via Gemini 2.5 Flash-Lite under the Free Plan daily cap. Source text is not stored in our database.';

  /// Fetches the user's current Free Plan daily quota status from Postgres.
  /// Fails closed to [AiQuotaStatus.disabled] if the RPC cannot be reached.
  Future<AiQuotaStatus> fetchQuotaStatus() async {
    try {
      final raw = await fetchQuotaRpc().timeout(const Duration(seconds: 10));
      if (raw == null) return AiQuotaStatus.disabled();
      final status = AiQuotaStatus.fromJson(raw);
      _lastRemainingToday = status.remainingToday;
      return status;
    } catch (_) {
      return AiQuotaStatus.disabled();
    }
  }

  @override
  Future<bool> testConnection() async {
    final status = await fetchQuotaStatus();
    return status.freePlanEnabled;
  }

  @override
  Future<StudyPackDraft> generateStudyPack(StudyPackRequest request) async {
    final validatedText = AiPromptBuilder.validateRequestSource(
      request,
      maxStudyChars: maxInputChars,
    );

    final payload = <String, dynamic>{
      'mode': request.mode.wireName,
      'questionCount': request.questionCount,
      'sourceLabel': request.sourceLabel,
      if (request.mode == GenerationMode.partyDeck) ...{
        'topic': validatedText,
        'difficulty': request.difficulty.name,
      } else
        'sourceText': validatedText,
    };

    final reply = await AiPromptBuilder.withBoundedRetry(
      () => _invokeWithTimeout(payload),
      retryDelay: retryDelay,
    );

    final map = _asMap(reply.data);
    if (map == null) {
      throw const AiGenerationException(
        code: AiErrorCode.invalidResponse,
        message: 'EduQuest Free Plan returned an unexpected response.',
      );
    }

    if (map['remaining_today'] is num) {
      _lastRemainingToday = (map['remaining_today'] as num).toInt();
    }

    try {
      // Defense-in-depth: re-run deterministic Dart validation & sanitization.
      return StudyPackParser.parseStructuredJson(
        map,
        providerMode: providerMode,
        existingQuestions: request.existingQuestions,
        fallbackTitle: request.sourceLabel,
      );
    } on FormatException catch (e) {
      throw AiGenerationException(
        code: AiErrorCode.invalidResponse,
        message: e.message,
      );
    }
  }

  Future<EdgeFunctionReply> _invokeWithTimeout(Map<String, dynamic> payload) async {
    try {
      final reply = await invokeEdgeFunction(functionName, payload).timeout(timeout);
      if (reply.status >= 200 && reply.status < 300) {
        return reply;
      }
      throw _mapError(reply);
    } on TimeoutException {
      throw AiGenerationException(
        code: AiErrorCode.timeout,
        message:
            'EduQuest Free Plan took longer than ${timeout.inSeconds}s. Your daily credit was not used; please retry.',
        retryable: true,
      );
    } on AiGenerationException {
      rethrow;
    } catch (_) {
      throw const AiGenerationException(
        code: AiErrorCode.network,
        message: 'Could not reach EduQuest Free Plan. Check your connection and try again.',
        retryable: true,
      );
    }
  }

  AiGenerationException _mapError(EdgeFunctionReply reply) {
    final map = _asMap(reply.data);
    final code = (map?['code'] as String?) ?? '';
    final serverMessage = map?['error'] as String?;

    if (reply.status == 401 || code == 'unauthorized') {
      return AiGenerationException(
        code: AiErrorCode.unauthorized,
        message: serverMessage ?? 'Please sign in to Cloud Mode to use the EduQuest Free Plan.',
        statusCode: reply.status,
      );
    }

    if (code == 'free_plan_disabled') {
      return AiGenerationException(
        code: AiErrorCode.freePlanDisabled,
        message: serverMessage ??
            'EduQuest Free Plan is currently paused. Switch to your own API key (BYOK) or NotebookLM Import.',
        canSwitchToByok: true,
        statusCode: reply.status,
      );
    }

    if (reply.status == 429 ||
        code == 'user_daily_limit' ||
        code == 'user_attempt_limit' ||
        code == 'global_daily_limit' ||
        code == 'global_monthly_limit') {
      if (map?['remaining_today'] is num) {
        _lastRemainingToday = (map!['remaining_today'] as num).toInt();
      } else {
        _lastRemainingToday = 0;
      }
      return AiGenerationException(
        code: AiErrorCode.quotaExhausted,
        message: serverMessage ??
            'Free Plan quota is full for today. Switch manually to your own API key (BYOK) or NotebookLM Import.',
        canSwitchToByok: true,
        statusCode: reply.status,
      );
    }

    if (reply.status == 400 || code == 'input_out_of_range' || code == 'invalid_input') {
      return AiGenerationException(
        code: AiErrorCode.inputTooLarge,
        message: serverMessage ?? 'Input does not meet Free Plan length limits.',
        canSwitchToByok: code == 'input_out_of_range',
        statusCode: reply.status,
      );
    }

    if (reply.status == 504 || code == 'upstream_timeout') {
      return AiGenerationException(
        code: AiErrorCode.timeout,
        message: serverMessage ??
            'The AI service timed out. Your daily credit was not consumed; please try again.',
        retryable: true,
        statusCode: reply.status,
      );
    }

    if (reply.status >= 500) {
      return AiGenerationException(
        code: AiErrorCode.network,
        message: serverMessage ??
            'EduQuest Free Plan is temporarily unavailable (HTTP ${reply.status}). Please try again.',
        retryable: true,
        statusCode: reply.status,
      );
    }

    return AiGenerationException(
      code: AiErrorCode.invalidResponse,
      message: serverMessage ?? 'Free Plan request failed (HTTP ${reply.status}).',
      statusCode: reply.status,
    );
  }

  Map<String, dynamic>? _asMap(dynamic data) {
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String && data.trim().startsWith('{')) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {
        return null;
      }
    }
    return null;
  }
}
