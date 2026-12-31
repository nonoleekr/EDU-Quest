import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../models/study_guide.dart';
import '../notebooklm_import_service.dart';
import '../study_pack_parser.dart';
import 'ai_prompt_builder.dart';
import 'ai_provider_adapter.dart';

/// Direct-from-client BYOK adapter for OpenRouter (browser-CORS friendly,
/// supports Gemini, Claude, OpenAI, and Llama models under one key).
class ByokOpenRouterAdapter implements AiProviderAdapter {
  ByokOpenRouterAdapter({
    required String apiKey,
    String? model,
    http.Client? httpClient,
    this.timeout = AiPromptBuilder.defaultTimeout,
    this.retryDelay = const Duration(milliseconds: 250),
  })  : _apiKey = apiKey.trim(),
        _model = (model?.trim().isNotEmpty ?? false) ? model!.trim() : defaultModel,
        _client = httpClient ?? http.Client();

  static const String defaultModel = 'google/gemini-2.5-flash-lite';
  static const String _chatUrl = 'https://openrouter.ai/api/v1/chat/completions';
  static const String _authKeyUrl = 'https://openrouter.ai/api/v1/auth/key';

  final String _apiKey;
  final String _model;
  final http.Client _client;
  final Duration timeout;
  final Duration retryDelay;

  @override
  String get providerMode => StudyProviderMode.byokOpenRouter;

  @override
  String get displayName => 'Your OpenRouter Key ($_model)';

  @override
  int get maxInputChars => NotebookLmImportService.byokMaxSourceChars;

  @override
  String get privacyNotice =>
      'Your study text is sent directly from this device to OpenRouter using your own API key. EduQuest servers never see your key.';

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $_apiKey',
        'HTTP-Referer': 'https://eduquest-quiz-2026.web.app',
        'X-Title': 'EduQuest',
      };

  @override
  Future<StudyPackDraft> generateStudyPack(StudyPackRequest request) async {
    if (_apiKey.isEmpty) {
      throw const AiGenerationException(
        code: AiErrorCode.unauthorized,
        message: 'Add your OpenRouter API key in AI Settings before generating.',
      );
    }

    final validatedText = AiPromptBuilder.validateRequestSource(
      request,
      maxStudyChars: maxInputChars,
    );
    final sanitizedRequest = StudyPackRequest(
      sourceText: validatedText,
      sourceLabel: request.sourceLabel,
      questionCount: request.questionCount,
      existingQuestions: request.existingQuestions,
      mode: request.mode,
      difficulty: request.difficulty,
    );

    final body = jsonEncode({
      'model': _model,
      'temperature': sanitizedRequest.mode == GenerationMode.partyDeck ? 0.5 : 0.2,
      'max_tokens': AiPromptBuilder.maxOutputTokens,
      'response_format': {'type': 'json_object'},
      'messages': [
        {'role': 'system', 'content': AiPromptBuilder.systemInstructionFor(sanitizedRequest.mode)},
        {'role': 'user', 'content': AiPromptBuilder.buildUserPrompt(sanitizedRequest)},
      ],
    });

    final response = await AiPromptBuilder.withBoundedRetry(
      () => _postWithTimeout(Uri.parse(_chatUrl), body),
      retryDelay: retryDelay,
    );

    final text = _extractMessageContent(response.body);
    final jsonMap = AiPromptBuilder.decodeJsonObject(text);
    try {
      return StudyPackParser.parseStructuredJson(
        jsonMap,
        providerMode: providerMode,
        existingQuestions: sanitizedRequest.existingQuestions,
        fallbackTitle: sanitizedRequest.sourceLabel,
      );
    } on FormatException catch (e) {
      throw AiGenerationException(
        code: AiErrorCode.invalidResponse,
        message: e.message,
      );
    }
  }

  @override
  Future<bool> testConnection() async {
    if (_apiKey.isEmpty) return false;
    try {
      final response = await _client
          .get(
            Uri.parse(_authKeyUrl),
            headers: {
              'Authorization': 'Bearer $_apiKey',
              'HTTP-Referer': 'https://eduquest-quiz-2026.web.app',
              'X-Title': 'EduQuest',
            },
          )
          .timeout(const Duration(seconds: 12));

      if (response.statusCode == 200) return true;
      throw _mapHttpError(response.statusCode);
    } on TimeoutException {
      throw const AiGenerationException(
        code: AiErrorCode.timeout,
        message: 'Timed out while verifying your OpenRouter API key.',
        retryable: true,
      );
    } on AiGenerationException {
      rethrow;
    } catch (_) {
      throw const AiGenerationException(
        code: AiErrorCode.network,
        message: 'Could not reach OpenRouter. Check your connection and try again.',
        retryable: true,
      );
    }
  }

  Future<http.Response> _postWithTimeout(Uri uri, String body) async {
    try {
      final response = await _client
          .post(uri, headers: _headers, body: body)
          .timeout(timeout);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response;
      }
      throw _mapHttpError(response.statusCode);
    } on TimeoutException {
      throw AiGenerationException(
        code: AiErrorCode.timeout,
        message: 'OpenRouter took longer than ${timeout.inSeconds}s to respond. Try shorter text or retry.',
        retryable: true,
      );
    } on AiGenerationException {
      rethrow;
    } catch (_) {
      throw const AiGenerationException(
        code: AiErrorCode.network,
        message: 'Network error while contacting OpenRouter.',
        retryable: true,
      );
    }
  }

  AiGenerationException _mapHttpError(int status) {
    if (status == 401 || status == 403) {
      return AiGenerationException(
        code: AiErrorCode.unauthorized,
        message: 'Your OpenRouter API key was rejected (HTTP $status). Check or replace it in AI Settings.',
        statusCode: status,
      );
    }
    if (status == 402) {
      return AiGenerationException(
        code: AiErrorCode.quotaExhausted,
        message: 'Your OpenRouter account has insufficient credits (HTTP 402). Top up or switch modes manually.',
        statusCode: status,
      );
    }
    if (status == 429) {
      return AiGenerationException(
        code: AiErrorCode.rateLimited,
        message: 'Your OpenRouter API key hit a rate limit (HTTP 429). Wait a moment or switch modes manually.',
        statusCode: status,
      );
    }
    if (status >= 500) {
      return AiGenerationException(
        code: AiErrorCode.network,
        message: 'OpenRouter is temporarily unavailable (HTTP $status). Please try again.',
        retryable: true,
        statusCode: status,
      );
    }
    return AiGenerationException(
      code: AiErrorCode.invalidResponse,
      message: 'OpenRouter rejected this request (HTTP $status).',
      statusCode: status,
    );
  }

  String _extractMessageContent(String rawBody) {
    try {
      final decoded = jsonDecode(rawBody) as Map<String, dynamic>;
      final choices = decoded['choices'] as List?;
      if (choices == null || choices.isEmpty) {
        throw const FormatException('No choices returned.');
      }
      final message = (choices.first as Map)['message'] as Map?;
      final content = message?['content'];
      if (content is String && content.trim().isNotEmpty) {
        return content.trim();
      }
      throw const FormatException('Empty content.');
    } catch (_) {
      throw const AiGenerationException(
        code: AiErrorCode.invalidResponse,
        message: 'OpenRouter returned an empty or unexpected response format.',
      );
    }
  }
}
