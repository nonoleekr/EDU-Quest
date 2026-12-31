import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/study_guide.dart';
import '../services/ai/ai_key_vault.dart';
import '../services/ai/ai_prompt_builder.dart';
import '../services/ai/ai_provider_adapter.dart';
import '../services/ai/byok_gemini_adapter.dart';
import '../services/ai/byok_openrouter_adapter.dart';
import '../services/ai/eduquest_free_plan_adapter.dart';
import 'repository_providers.dart';

/// Local key vault for personal BYOK API keys (never persisted to Supabase).
final aiKeyVaultProvider = Provider<AiKeyVault>((ref) => AiKeyVault());

/// Injectable HTTP client for BYOK adapters (overridden with MockClient in tests).
final aiHttpClientProvider = Provider<http.Client>((ref) => http.Client());

/// Free Plan adapter backed by the `ai-study-generate` Supabase Edge Function
/// in Cloud Mode; null in Local Demo Mode (forcing explicit BYOK / NotebookLM).
final freePlanAdapterProvider = Provider<AiProviderAdapter?>((ref) {
  final useSupabase = ref.watch(isSupabaseConfiguredProvider);
  if (!useSupabase) return null;
  return EduQuestFreePlanAdapter.fromSupabase(Supabase.instance.client);
});

/// Live Free Plan daily quota status for the HUD badge (disabled in Demo Mode).
final aiQuotaStatusProvider = FutureProvider<AiQuotaStatus>((ref) async {
  final adapter = ref.watch(freePlanAdapterProvider);
  if (adapter is EduQuestFreePlanAdapter) {
    return adapter.fetchQuotaStatus();
  }
  return AiQuotaStatus.disabled();
});

/// Active user-selected AI mode. Defaults to [AiMode.freePlan] and NEVER
/// silently switches billing modes on error (fail closed).
final aiModeProvider = StateProvider<AiMode>((ref) => AiMode.freePlan);

class ByokConfigNotifier extends StateNotifier<AsyncValue<StoredByokConfig?>> {
  ByokConfigNotifier(this._vault, this._client) : super(const AsyncValue.loading()) {
    load();
  }

  final AiKeyVault _vault;
  final http.Client _client;

  Future<void> load() async {
    try {
      final config = await _vault.loadConfig();
      if (mounted) state = AsyncValue.data(config);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  /// Validates the key via a zero-token connectivity check (unless [verifyKey]
  /// is false) and stores it strictly locally in [AiKeyVault].
  Future<void> saveAndVerify({
    required ByokProvider provider,
    required String apiKey,
    String? customModel,
    bool rememberOnWeb = false,
    bool verifyKey = true,
  }) async {
    final config = StoredByokConfig(
      provider: provider,
      apiKey: apiKey.trim(),
      customModel: customModel,
      rememberOnWeb: rememberOnWeb,
    );

    if (verifyKey) {
      final adapter = _buildAdapter(config);
      final ok = await adapter.testConnection();
      if (!ok) {
        throw const AiGenerationException(
          code: AiErrorCode.unauthorized,
          message: 'API key verification failed. Check the key and try again.',
        );
      }
    }

    await _vault.saveConfig(config);
    if (mounted) state = AsyncValue.data(config);
  }

  Future<void> clearKey() async {
    await _vault.clearKey();
    if (mounted) state = const AsyncValue.data(null);
  }

  AiProviderAdapter _buildAdapter(StoredByokConfig config) {
    switch (config.provider) {
      case ByokProvider.gemini:
        return ByokGeminiAdapter(
          apiKey: config.apiKey,
          model: config.customModel,
          httpClient: _client,
        );
      case ByokProvider.openRouter:
        return ByokOpenRouterAdapter(
          apiKey: config.apiKey,
          model: config.customModel,
          httpClient: _client,
        );
    }
  }
}

final byokConfigProvider =
    StateNotifierProvider<ByokConfigNotifier, AsyncValue<StoredByokConfig?>>((ref) {
  return ByokConfigNotifier(
    ref.watch(aiKeyVaultProvider),
    ref.watch(aiHttpClientProvider),
  );
});

/// Resolves the exact adapter for the currently selected [AiMode] without
/// falling back across billing modes.
final activeAiAdapterProvider = Provider<AiProviderAdapter?>((ref) {
  final mode = ref.watch(aiModeProvider);
  final byok = ref.watch(byokConfigProvider).valueOrNull;
  final client = ref.watch(aiHttpClientProvider);

  switch (mode) {
    case AiMode.freePlan:
      return ref.watch(freePlanAdapterProvider);
    case AiMode.byokGemini:
      if (byok == null || byok.provider != ByokProvider.gemini || !byok.hasKey) {
        return null;
      }
      return ByokGeminiAdapter(
        apiKey: byok.apiKey,
        model: byok.customModel,
        httpClient: client,
      );
    case AiMode.byokOpenRouter:
      if (byok == null || byok.provider != ByokProvider.openRouter || !byok.hasKey) {
        return null;
      }
      return ByokOpenRouterAdapter(
        apiKey: byok.apiKey,
        model: byok.customModel,
        httpClient: client,
      );
    case AiMode.notebookLmImport:
      return null;
  }
});

/// Coordinates Pre-Send Preview construction and fail-closed generation.
class AiStudyService {
  AiStudyService({
    required this.mode,
    required this.adapter,
    required this.isCloudMode,
  });

  final AiMode mode;
  final AiProviderAdapter? adapter;
  final bool isCloudMode;

  PreSendPreview buildPreview(StudyPackRequest request) {
    final active = _requireAdapter();
    final normalized = request.sourceText.trim();
    return PreSendPreview(
      charCount: normalized.length,
      maxChars: active.maxInputChars,
      sourceLabel: request.sourceLabel,
      providerName: active.displayName,
      providerMode: active.providerMode,
      privacyNotice: active.privacyNotice,
    );
  }

  Future<StudyPackDraft> generate(StudyPackRequest request) async {
    final active = _requireAdapter();
    // Validate bounds before issuing any network call.
    try {
      AiPromptBuilder.validateRequestSource(
        request,
        maxStudyChars: active.maxInputChars,
      );
    } on FormatException catch (e) {
      throw AiGenerationException(
        code: AiErrorCode.inputTooLarge,
        message: e.message,
      );
    }
    return active.generateStudyPack(request);
  }

  AiProviderAdapter _requireAdapter() {
    if (mode == AiMode.freePlan && !isCloudMode) {
      throw const AiGenerationException(
        code: AiErrorCode.demoModeRequiresCloud,
        message:
            'EduQuest Free Plan requires signing in to Cloud Mode. In Local Demo Mode, use NotebookLM Import or your own API key (BYOK).',
        canSwitchToByok: true,
      );
    }
    final active = adapter;
    if (active == null) {
      throw AiGenerationException(
        code: AiErrorCode.notConfigured,
        message: mode == AiMode.freePlan
            ? 'EduQuest Free Plan is not configured yet. Switch to your own API key or use NotebookLM Import.'
            : 'Add and verify your API key in AI Settings before generating.',
        canSwitchToByok: mode == AiMode.freePlan,
      );
    }
    return active;
  }
}

final aiStudyServiceProvider = Provider<AiStudyService>((ref) {
  return AiStudyService(
    mode: ref.watch(aiModeProvider),
    adapter: ref.watch(activeAiAdapterProvider),
    isCloudMode: ref.watch(isSupabaseConfiguredProvider),
  );
});
