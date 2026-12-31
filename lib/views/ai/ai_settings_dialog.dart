import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/ai_providers.dart';
import '../../providers/repository_providers.dart';
import '../../services/ai/ai_key_vault.dart';
import '../../services/ai/ai_provider_adapter.dart';
import '../../services/ai/byok_gemini_adapter.dart';
import '../../services/ai/byok_openrouter_adapter.dart';
import '../../theme/pixel_theme.dart';
import '../../widgets/pixel/pixel_badge.dart';
import '../../widgets/pixel/pixel_button.dart';
import '../../widgets/pixel/pixel_panel.dart';
import '../../widgets/pixel/pixel_sprites.dart';
import '../../widgets/pixel/pixel_text_field.dart';

Future<void> showAiSettingsDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const AiSettingsDialog(),
  );
}

/// 16-bit RPG dialog for choosing between EduQuest Free Plan, personal Gemini
/// AI Studio BYOK, and personal OpenRouter BYOK. Enforces fail-closed mode
/// selection and Web session-only key storage by default.
class AiSettingsDialog extends ConsumerStatefulWidget {
  const AiSettingsDialog({super.key});

  @override
  ConsumerState<AiSettingsDialog> createState() => _AiSettingsDialogState();
}

class _AiSettingsDialogState extends ConsumerState<AiSettingsDialog> {
  final _apiKeyController = TextEditingController();
  final _modelController = TextEditingController();

  late AiMode _selectedMode;
  bool _obscureKey = true;
  bool _rememberOnWeb = false;
  bool _saving = false;
  bool _clearing = false;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    final currentMode = ref.read(aiModeProvider);
    _selectedMode =
        currentMode == AiMode.notebookLmImport ? AiMode.freePlan : currentMode;
    final stored = ref.read(byokConfigProvider).valueOrNull;
    if (stored != null) {
      _rememberOnWeb = stored.rememberOnWeb;
      if (stored.customModel != null) {
        _modelController.text = stored.customModel!;
      }
    }
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    _modelController.dispose();
    super.dispose();
  }

  ByokProvider? get _selectedByokProvider {
    switch (_selectedMode) {
      case AiMode.byokGemini:
        return ByokProvider.gemini;
      case AiMode.byokOpenRouter:
        return ByokProvider.openRouter;
      case AiMode.freePlan:
      case AiMode.notebookLmImport:
        return null;
    }
  }

  Future<void> _saveAndVerifyKey() async {
    final provider = _selectedByokProvider;
    if (provider == null) return;

    final rawKey = _apiKeyController.text.trim();
    if (rawKey.isEmpty) {
      setState(() {
        _statusIsError = true;
        _statusMessage = 'Paste your API key before verifying.';
      });
      return;
    }

    setState(() {
      _saving = true;
      _statusMessage = null;
      _statusIsError = false;
    });

    try {
      await ref.read(byokConfigProvider.notifier).saveAndVerify(
            provider: provider,
            apiKey: rawKey,
            customModel: _modelController.text.trim().isEmpty
                ? null
                : _modelController.text.trim(),
            rememberOnWeb: _rememberOnWeb,
          );
      ref.read(aiModeProvider.notifier).state = _selectedMode;
      if (!mounted) return;
      _apiKeyController.clear();
      setState(() {
        _saving = false;
        _statusIsError = false;
        _statusMessage = 'Key verified and saved locally on this device.';
      });
    } on AiGenerationException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _statusIsError = true;
        _statusMessage = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _statusIsError = true;
        _statusMessage = 'Verification failed: $e';
      });
    }
  }

  Future<void> _clearSavedKey() async {
    setState(() {
      _clearing = true;
      _statusMessage = null;
      _statusIsError = false;
    });
    await ref.read(byokConfigProvider.notifier).clearKey();
    if (!mounted) return;
    _apiKeyController.clear();
    _modelController.clear();
    setState(() {
      _clearing = false;
      _rememberOnWeb = false;
      _statusIsError = false;
      _statusMessage = 'Saved API key cleared from this device.';
    });
  }

  void _selectMode(AiMode mode) {
    setState(() {
      _selectedMode = mode;
      _statusMessage = null;
      _statusIsError = false;
    });
    ref.read(aiModeProvider.notifier).state = mode;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    final isCloud = ref.watch(isSupabaseConfiguredProvider);
    final quotaAsync = ref.watch(aiQuotaStatusProvider);
    final storedConfig = ref.watch(byokConfigProvider).valueOrNull;
    final vault = ref.watch(aiKeyVaultProvider);
    final isWeb = vault.isWeb;

    final selectedByok = _selectedByokProvider;
    final hasMatchingStoredKey = storedConfig != null &&
        storedConfig.hasKey &&
        storedConfig.provider == selectedByok;

    return AlertDialog(
      title: Row(
        children: [
          const PixelSpriteIcon(PixelSprite.key, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'AI Engine Settings',
              style: PixelTheme.displayStyle(15, color: tokens.ink),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Choose how EduQuest powers AI generation. EduQuest never silently switches billing modes if a quota runs out.',
                style: PixelTheme.bodyStyle(13, color: tokens.mutedInk, height: 1.4),
              ),
              const SizedBox(height: 14),
              _ModeOptionTile(
                key: const Key('ai_mode_free_plan'),
                title: 'EduQuest Free Plan',
                subtitle: isCloud
                    ? 'Server-managed daily allowance (no personal key needed).'
                    : 'Requires Cloud Mode sign-in. Use BYOK or NotebookLM in Demo Mode.',
                selected: _selectedMode == AiMode.freePlan,
                badge: _buildFreePlanQuotaBadge(tokens, isCloud, quotaAsync),
                onTap: () => _selectMode(AiMode.freePlan),
              ),
              const SizedBox(height: 10),
              _ModeOptionTile(
                key: const Key('ai_mode_byok_gemini'),
                title: 'Your Gemini Key (AI Studio)',
                subtitle: 'Direct browser-safe request to Google Gemini API. Key stays local.',
                selected: _selectedMode == AiMode.byokGemini,
                badge: storedConfig?.provider == ByokProvider.gemini && storedConfig!.hasKey
                    ? PixelBadge(
                        compact: true,
                        color: tokens.success,
                        textColor: Colors.white,
                        label: 'Saved: ${storedConfig.maskedKey}',
                      )
                    : null,
                onTap: () => _selectMode(AiMode.byokGemini),
              ),
              const SizedBox(height: 10),
              _ModeOptionTile(
                key: const Key('ai_mode_byok_openrouter'),
                title: 'Your OpenRouter Key',
                subtitle: 'Direct browser-safe request via OpenRouter. Key stays local.',
                selected: _selectedMode == AiMode.byokOpenRouter,
                badge: storedConfig?.provider == ByokProvider.openRouter && storedConfig!.hasKey
                    ? PixelBadge(
                        compact: true,
                        color: tokens.success,
                        textColor: Colors.white,
                        label: 'Saved: ${storedConfig.maskedKey}',
                      )
                    : null,
                onTap: () => _selectMode(AiMode.byokOpenRouter),
              ),
              if (selectedByok != null) ...[
                const SizedBox(height: 16),
                PixelPanel(
                  color: tokens.surfaceAlt,
                  shadowOffset: const Offset(2, 2),
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              selectedByok == ByokProvider.gemini
                                  ? 'Gemini AI Studio Key'
                                  : 'OpenRouter API Key',
                              style: PixelTheme.displayStyle(12, color: tokens.ink),
                            ),
                          ),
                          if (hasMatchingStoredKey)
                            PixelButton(
                              key: const Key('clear_api_key_button'),
                              label: 'Clear Key',
                              compact: true,
                              variant: PixelButtonVariant.danger,
                              isLoading: _clearing,
                              onPressed: _clearing || _saving ? null : _clearSavedKey,
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: PixelTextField(
                              key: const Key('byok_api_key_field'),
                              controller: _apiKeyController,
                              obscureText: _obscureKey,
                              isDense: true,
                              labelText: hasMatchingStoredKey
                                  ? 'Replace API Key (${storedConfig.maskedKey})'
                                  : 'Paste API Key',
                              hintText: selectedByok == ByokProvider.gemini
                                  ? 'AIza...'
                                  : 'sk-or-v1-...',
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: _obscureKey ? 'Show key' : 'Hide key',
                            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                            icon: Icon(_obscureKey ? Icons.visibility : Icons.visibility_off),
                            onPressed: () => setState(() => _obscureKey = !_obscureKey),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      PixelTextField(
                        key: const Key('byok_model_field'),
                        controller: _modelController,
                        isDense: true,
                        labelText: 'Custom Model (optional)',
                        hintText: selectedByok == ByokProvider.gemini
                            ? ByokGeminiAdapter.defaultModel
                            : ByokOpenRouterAdapter.defaultModel,
                      ),
                      if (isWeb) ...[
                        const SizedBox(height: 12),
                        PixelPanel(
                          key: const Key('web_xss_warning_banner'),
                          color: tokens.surface,
                          borderColor: tokens.flame,
                          shadowOffset: Offset.zero,
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Web Browser Key Storage',
                                style: PixelTheme.displayStyle(11, color: tokens.flame),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'By default on Web, your API key stays in memory for this session only and clears when you close the tab.',
                                style: PixelTheme.bodyStyle(12, color: tokens.ink, height: 1.35),
                              ),
                              const SizedBox(height: 6),
                              CheckboxListTile(
                                key: const Key('remember_on_web_checkbox'),
                                value: _rememberOnWeb,
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                controlAffinity: ListTileControlAffinity.leading,
                                title: Text(
                                  'Remember key on this browser',
                                  style: PixelTheme.bodyStyle(
                                    12,
                                    color: tokens.ink,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(
                                  'XSS risk: only enable on a trusted personal device. Browser storage can be read by malicious scripts.',
                                  style: PixelTheme.bodyStyle(
                                    11,
                                    color: tokens.mutedInk,
                                    height: 1.3,
                                  ),
                                ),
                                onChanged: (v) => setState(() => _rememberOnWeb = v ?? false),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      PixelButton(
                        key: const Key('verify_save_key_button'),
                        label: 'Verify & Save Key',
                        variant: PixelButtonVariant.gold,
                        isLoading: _saving,
                        expand: true,
                        onPressed: _saving || _clearing ? null : _saveAndVerifyKey,
                      ),
                    ],
                  ),
                ),
              ],
              if (_statusMessage != null) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: PixelPanel(
                    color: _statusIsError
                        ? tokens.danger.withValues(alpha: 0.12)
                        : tokens.success.withValues(alpha: 0.12),
                    borderColor: _statusIsError ? tokens.danger : tokens.success,
                    shadowOffset: Offset.zero,
                    padding: const EdgeInsets.all(10),
                    child: Text(
                      _statusMessage!,
                      style: PixelTheme.bodyStyle(
                        12,
                        color: _statusIsError ? tokens.danger : tokens.success,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (storedConfig != null && storedConfig.hasKey && selectedByok == null)
          PixelButton(
            label: 'Clear Saved Key',
            compact: true,
            variant: PixelButtonVariant.outline,
            isLoading: _clearing,
            onPressed: _clearing ? null : _clearSavedKey,
          ),
        PixelButton(
          label: 'Done',
          compact: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Widget _buildFreePlanQuotaBadge(
    PixelThemeTokens tokens,
    bool isCloud,
    AsyncValue<AiQuotaStatus> quotaAsync,
  ) {
    if (!isCloud) {
      return PixelBadge(
        compact: true,
        color: tokens.surfaceAlt,
        textColor: tokens.mutedInk,
        label: 'Cloud Mode Only',
      );
    }
    return quotaAsync.when(
      loading: () => PixelBadge(
        compact: true,
        color: tokens.surfaceAlt,
        textColor: tokens.mutedInk,
        label: 'Checking quota...',
      ),
      error: (_, _) => PixelBadge(
        compact: true,
        color: tokens.surfaceAlt,
        textColor: tokens.danger,
        label: 'Quota Unavailable',
      ),
      data: (quota) {
        if (!quota.freePlanEnabled) {
          return PixelBadge(
            compact: true,
            color: tokens.danger,
            textColor: Colors.white,
            label: 'Paused',
          );
        }
        return PixelBadge(
          compact: true,
          color: quota.canGenerate ? tokens.gold : tokens.surfaceAlt,
          textColor: quota.canGenerate ? tokens.onGold : tokens.danger,
          label: '${quota.remainingToday}/${quota.perUserDailyLimit} left today',
        );
      },
    );
  }
}

class _ModeOptionTile extends StatelessWidget {
  const _ModeOptionTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    return Semantics(
      button: true,
      selected: selected,
      child: PixelPanel(
        onTap: onTap,
        color: selected ? tokens.primary.withValues(alpha: 0.12) : tokens.surface,
        borderColor: selected ? tokens.primary : tokens.border,
        shadowOffset: selected ? const Offset(2, 2) : const Offset(4, 4),
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (selected)
                  const PixelSpriteIcon(PixelSprite.check, size: 16)
                else
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      border: Border.all(color: tokens.border, width: 2),
                      color: tokens.surface,
                    ),
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: PixelTheme.displayStyle(12, color: tokens.ink),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: PixelTheme.bodyStyle(12, color: tokens.mutedInk, height: 1.35),
            ),
            if (badge != null) ...[
              const SizedBox(height: 8),
              badge!,
            ],
          ],
        ),
      ),
    );
  }
}
