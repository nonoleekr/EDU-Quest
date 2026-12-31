import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../models/study_guide.dart';
import '../notebooklm_import_service.dart';
import '../study_pack_parser.dart';
import 'ai_prompt_builder.dart';
import 'ai_provider_adapter.dart';

/// Direct-from-client BYOK adapter for Google Gemini AI Studio.
/// Sends the API key strictly via the `x-goog-api-key` header (never in URLs).
class ByokGeminiAdapter implements AiProviderAdapter {
  ByokGeminiAdapter({
    required String apiKey,
    String? model,
    http.Client? httpClient,
    this.timeout = AiPromptBuilder.defaultTimeout,
    this.retryDelay = const Duration(milliseconds: 250),
  })  : _apiKey = apiKey.trim(),
        _model = (model?.trim().isNotEmpty ?? false) ? model!.trim() : defaultModel,
        _client = httpClient ?? http.Client();

  static const String defaultModel = 'gemini-2.5-flash-lite';
  static const String _baseUrl = 'https://generativelanguage.googleapis.com/v1beta/models';

  final String _apiKey;
  final String _model;
  final http.Client _client;
  final Duration timeout;
  final Duration retryDelay;

  @override
  String get providerMode => StudyProviderMode.byokGemini;

  @override
  String get displayName => 'Your Gemini Key ($_model)';

  @override
  int get maxInputChars => NotebookLmImportService.byokMaxSourceChars;

  @override
  String get privacyNotice =>
      'Your study text is sent directly from this device to Google Gemini using your own API key. EduQuest servers never see your key.';

  @override
  Future<StudyPackDraft> generateStudyPack(StudyPackRequest request) async {
    if (_apiKey.isEmpty) {
      throw const AiGenerationException(
        code: AiErrorCode.unauthorized,
        message: 'Add your Gemini API key in AI Settings before generating.',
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

    final uri = Uri.parse('$_baseUrl/$_model:generateContent');
    final body = jsonEncode({
      'systemInstruction': {
        'parts': [
          {'text': AiPromptBuilder.systemInstructionFor(sanitizedRequest.mode)},
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': AiPromptBuilder.buildUserPrompt(sanitizedRequest)},
          ],
        },
      ],
      'generationConfig': {
        'temperature': sanitizedRequest.mode == GenerationMode.partyDeck ? 0.5 : 0.2,
        'maxOutputTokens': AiPromptBuilder.maxOutputTokens,
        'responseMimeType': 'application/json',
        'responseSchema': AiPromptBuilder.geminiResponseSchema(),
      },
    });

    final response = await AiPromptBuilder.withBoundedRetry(
      () => _postWithTimeout(uri, body),
      retryDelay: retryDelay,
    );

    final text = _extractCandidateText(response.body);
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
    final uri = Uri.parse('$_baseUrl/$_model');
    try {
      final response = await _client
          .get(
            uri,
            headers: {'x-goog-api-key': _apiKey},
          )
          .timeout(const Duration(seconds: 12));

      if (response.statusCode == 200) return true;
      throw _mapHttpError(response.statusCode);
    } on TimeoutException {
      throw const AiGenerationException(
        code: AiErrorCode.timeout,
        message: 'Timed out while verifying your Gemini API key.',
        retryable: true,
      );
    } on AiGenerationException {
      rethrow;
    } catch (_) {
      throw const AiGenerationException(
        code: AiErrorCode.network,
        message: 'Could not reach Google Gemini. Check your connection and try again.',
        retryable: true,
      );
    }
  }

  Future<http.Response> _postWithTimeout(Uri uri, String body) async {
    try {
      final response = await _client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'x-goog-api-key': _apiKey,
            },
            body: body,
          )
          .timeout(timeout);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response;
      }
      throw _mapHttpError(response.statusCode);
    } on TimeoutException {
      throw AiGenerationException(
        code: AiErrorCode.timeout,
        message: 'Gemini took longer than ${timeout.inSeconds}s to respond. Try shorter text or retry.',
        retryable: true,
      );
    } on AiGenerationException {
      rethrow;
    } catch (_) {
      throw const AiGenerationException(
        code: AiErrorCode.network,
        message: 'Network error while contacting Google Gemini.',
        retryable: true,
      );
    }
  }

  AiGenerationException _mapHttpError(int status) {
    if (status == 401 || status == 403) {
      return AiGenerationException(
        code: AiErrorCode.unauthorized,
        message: 'Your Gemini API key was rejected (HTTP $status). Check or replace it in AI Settings.',
        statusCode: status,
      );
    }
    if (status == 429) {
      return AiGenerationException(
        code: AiErrorCode.rateLimited,
        message: 'Your Gemini API key hit its rate or quota limit (HTTP 429). Wait a moment or switch providers manually.',
        statusCode: status,
      );
    }
    if (status >= 500) {
      return AiGenerationException(
        code: AiErrorCode.network,
        message: 'Google Gemini is temporarily unavailable (HTTP $status). Please try again.',
        retryable: true,
        statusCode: status,
      );
    }
    return AiGenerationException(
      code: AiErrorCode.invalidResponse,
      message: 'Gemini rejected this request (HTTP $status).',
      statusCode: status,
    );
  }

  String _extractCandidateText(String rawBody) {
    try {
      final decoded = jsonDecode(rawBody) as Map<String, dynamic>;
      final candidates = decoded['candidates'] as List?;
      if (candidates == null || candidates.isEmpty) {
        throw const FormatException('No candidates returned.');
      }
      final content = (candidates.first as Map)['content'] as Map?;
      final parts = content?['parts'] as List?;
      if (parts == null || parts.isEmpty) {
        throw const FormatException('Empty candidate parts.');
      }
      final text = parts
          .whereType<Map>()
          .map((p) => p['text'])
          .whereType<String>()
          .join('\n')
          .trim();
      if (text.isEmpty) throw const FormatException('Empty model output.');
      return text;
    } catch (_) {
      throw const AiGenerationException(
        code: AiErrorCode.invalidResponse,
        message: 'Gemini returned an empty or unexpected response format.',
      );
    }
  }
}
