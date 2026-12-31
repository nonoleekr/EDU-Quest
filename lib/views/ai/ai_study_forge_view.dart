import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';

import '../../models/question.dart';
import '../../models/quiz.dart';
import '../../models/study_guide.dart';
import '../../providers/ai_providers.dart';
import '../../providers/auth_provider.dart';
import '../../providers/quiz_providers.dart';
import '../../providers/repository_providers.dart';
import '../../services/ai/ai_key_vault.dart';
import '../../services/ai/ai_prompt_builder.dart';
import '../../services/ai/ai_provider_adapter.dart';
import '../../services/ai/source_text_extractor.dart';
import '../../services/notebooklm_import_service.dart';
import '../../theme/pixel_theme.dart';
import '../../widgets/navigation_shell.dart';
import '../../widgets/pixel/pixel_badge.dart';
import '../../widgets/pixel/pixel_button.dart';
import '../../widgets/pixel/pixel_panel.dart';
import '../../widgets/pixel/pixel_responsive.dart';
import '../../widgets/pixel/pixel_sprites.dart';
import '../../widgets/pixel/pixel_text_field.dart';
import 'ai_settings_dialog.dart';
import 'study_guide_viewer_view.dart';

enum _ForgeTab { aiGenerate, notebookLm, savedTomes }

/// 16-bit Cozy Classroom RPG workspace for forging AI Study Tomes & quizzes,
/// importing Day-1 zero-cost NotebookLM study packs, and managing saved tomes.
class AiStudyForgeView extends ConsumerStatefulWidget {
  const AiStudyForgeView({
    super.key,
    this.initialQuizId,
    this.onStartSoloPractice,
  });

  /// When opened from a specific teacher quiz, pre-selects that quiz as the
  /// save target.
  final String? initialQuizId;

  /// Invoked when a student launches Solo Practice from a local Study Tome.
  final VoidCallback? onStartSoloPractice;

  @override
  ConsumerState<AiStudyForgeView> createState() => _AiStudyForgeViewState();
}

class _AiStudyForgeViewState extends ConsumerState<AiStudyForgeView> {
  static const _newQuizSentinel = '__create_new_quiz__';
  static const _categories = [
    'General Knowledge',
    'Computing Basics',
    'Technology',
    'Science',
    'Mathematics',
  ];

  final _sourceController = TextEditingController();
  final _topicController = TextEditingController();
  final _nlmController = TextEditingController();
  final _draftTitleController = TextEditingController();
  final _draftSummaryController = TextEditingController();
  final _newQuizTitleController = TextEditingController();

  _ForgeTab _activeTab = _ForgeTab.aiGenerate;
  GenerationMode _generationMode = GenerationMode.studyPack;
  PartyDifficulty _partyDifficulty = PartyDifficulty.mixed;
  int _questionCount = 5;
  String _sourceLabel = 'Pasted notes';
  bool _showPromptPreview = false;

  bool _generating = false;
  bool _saving = false;
  String? _inlineError;
  AiGenerationException? _generationError;
  String? _successBanner;

  StudyPackDraft? _draft;
  List<bool> _selectedNotes = [];
  List<bool> _selectedQuestions = [];
  String? _targetQuizId;
  String _newQuizCategory = _categories.first;
  bool _publishTeacherGuide = true;

  @override
  void initState() {
    super.initState();
    _targetQuizId = widget.initialQuizId;
  }

  @override
  void dispose() {
    _sourceController.dispose();
    _topicController.dispose();
    _nlmController.dispose();
    _draftTitleController.dispose();
    _draftSummaryController.dispose();
    _newQuizTitleController.dispose();
    super.dispose();
  }

  Future<void> _pickSourceFile() async {
    setState(() {
      _inlineError = null;
      _generationError = null;
    });
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Study documents',
            extensions: ['txt', 'md', 'markdown', 'pdf'],
            mimeTypes: ['text/plain', 'text/markdown', 'application/pdf'],
            uniformTypeIdentifiers: [
              'public.plain-text',
              'net.daringfireball.markdown',
              'com.adobe.pdf',
            ],
          ),
        ],
      );
      if (file == null) return;

      final bytes = await file.readAsBytes();
      final maxChars = ref.read(activeAiAdapterProvider)?.maxInputChars ??
          NotebookLmImportService.byokMaxSourceChars;
      final extracted = SourceTextExtractor.extractFromBytes(
        bytes,
        fileName: file.name,
        maxChars: maxChars,
      );
      if (!mounted) return;
      setState(() {
        _sourceController.text = extracted;
        _sourceLabel = file.name;
      });
    } on FormatException catch (e) {
      if (mounted) setState(() => _inlineError = e.message);
    } catch (_) {
      if (mounted) {
        setState(() {
          _inlineError = 'Could not read that file. Try pasting your notes directly.';
        });
      }
    }
  }

  Future<void> _startAiGenerationFlow() async {
    setState(() {
      _inlineError = null;
      _generationError = null;
      _successBanner = null;
    });

    final rawSource = _generationMode == GenerationMode.studyPack
        ? _sourceController.text.trim()
        : _topicController.text.trim();
    final sourceLabel = _generationMode == GenerationMode.studyPack
        ? _sourceLabel
        : 'Party Deck Topic';

    final request = StudyPackRequest(
      sourceText: rawSource,
      sourceLabel: sourceLabel,
      questionCount: _questionCount,
      mode: _generationMode,
      difficulty: _partyDifficulty,
    );

    final service = ref.read(aiStudyServiceProvider);

    final PreSendPreview preview;
    try {
      preview = service.buildPreview(request);
      AiPromptBuilder.validateRequestSource(
        request,
        maxStudyChars: preview.maxChars,
      );
    } on AiGenerationException catch (e) {
      setState(() => _generationError = e);
      return;
    } on FormatException catch (e) {
      setState(() => _inlineError = e.message);
      return;
    }

    final confirmed = await _showPreSendPreviewDialog(preview);
    if (confirmed != true || !mounted) return;

    setState(() {
      _generating = true;
      _inlineError = null;
      _generationError = null;
    });

    try {
      final draft = await service.generate(request);
      if (!mounted) return;
      ref.invalidate(aiQuotaStatusProvider);
      _loadDraftForReview(draft, sourceLabel: sourceLabel);
    } on AiGenerationException catch (e) {
      if (!mounted) return;
      // Fail closed: NEVER change aiModeProvider automatically.
      setState(() {
        _generating = false;
        _generationError = e;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _generating = false;
        _inlineError = 'Generation failed: $e';
      });
    }
  }

  Future<bool?> _showPreSendPreviewDialog(PreSendPreview preview) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) {
        final tokens = ctx.pixel;
        return AlertDialog(
          title: Row(
            children: [
              const PixelSpriteIcon(PixelSprite.spark, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Pre-Send Preview',
                  style: PixelTheme.displayStyle(15, color: tokens.ink),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Review what will be sent before EduQuest contacts an AI provider:',
                  style: PixelTheme.bodyStyle(13, color: tokens.mutedInk, height: 1.4),
                ),
                const SizedBox(height: 12),
                PixelPanel(
                  color: tokens.surfaceAlt,
                  shadowOffset: Offset.zero,
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _PreviewRow(label: 'Engine', value: preview.providerName),
                      const SizedBox(height: 6),
                      _PreviewRow(label: 'Source', value: preview.sourceLabel),
                      const SizedBox(height: 6),
                      _PreviewRow(
                        label: 'Characters',
                        value: '${preview.charCount} / ${preview.maxChars}',
                      ),
                      const SizedBox(height: 6),
                      _PreviewRow(
                        label: 'Mode',
                        value: _generationMode == GenerationMode.studyPack
                            ? 'Study Pack ($_questionCount Qs)'
                            : 'Party Deck · ${_partyDifficulty.name} ($_questionCount Qs)',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  preview.privacyNotice,
                  style: PixelTheme.bodyStyle(12, color: tokens.mutedInk, height: 1.4),
                ),
              ],
            ),
          ),
          actions: [
            PixelButton(
              key: const Key('presend_cancel_button'),
              label: 'Cancel',
              compact: true,
              variant: PixelButtonVariant.outline,
              onPressed: () => Navigator.pop(ctx, false),
            ),
            PixelButton(
              key: const Key('presend_confirm_button'),
              label: 'Send & Generate',
              compact: true,
              variant: PixelButtonVariant.gold,
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ],
        );
      },
    );
  }

  void _parseNotebookLmOutput() {
    setState(() {
      _inlineError = null;
      _generationError = null;
      _successBanner = null;
    });
    try {
      final draft = NotebookLmImportService.parseOutput(_nlmController.text);
      _loadDraftForReview(draft, sourceLabel: 'NotebookLM Import');
    } on FormatException catch (e) {
      setState(() => _inlineError = e.message);
    }
  }

  void _loadDraftForReview(StudyPackDraft draft, {required String sourceLabel}) {
    final quizzes = ref.read(teacherQuizzesProvider).valueOrNull ?? const <Quiz>[];
    String? initialTarget = _targetQuizId;
    if (initialTarget == null) {
      if (widget.initialQuizId != null) {
        initialTarget = widget.initialQuizId;
      } else if (quizzes.isNotEmpty) {
        initialTarget = quizzes.first.id;
      } else {
        initialTarget = _newQuizSentinel;
      }
    }

    setState(() {
      _generating = false;
      _draft = draft;
      _sourceLabel = sourceLabel;
      _draftTitleController.text = draft.title;
      _draftSummaryController.text = draft.summaryMd;
      _newQuizTitleController.text = draft.title;
      _selectedNotes = List<bool>.filled(draft.notes.length, true);
      _selectedQuestions = List<bool>.filled(draft.questions.length, true);
      _targetQuizId = initialTarget;
      _inlineError = null;
      _generationError = null;
    });
  }

  List<StudyNote> get _keptNotes {
    final draft = _draft;
    if (draft == null) return const [];
    return [
      for (var i = 0; i < draft.notes.length; i++)
        if (i < _selectedNotes.length && _selectedNotes[i]) draft.notes[i],
    ];
  }

  List<Question> get _keptQuestions {
    final draft = _draft;
    if (draft == null) return const [];
    return [
      for (var i = 0; i < draft.questions.length; i++)
        if (i < _selectedQuestions.length && _selectedQuestions[i]) draft.questions[i],
    ];
  }

  Future<void> _saveForTeacher() async {
    final draft = _draft;
    final user = ref.read(authProvider).user;
    if (draft == null || user == null) return;

    final title = _draftTitleController.text.trim();
    if (title.isEmpty) {
      setState(() => _inlineError = 'Give your Study Tome a title before saving.');
      return;
    }

    final keptNotes = _keptNotes;
    final keptQuestions = _keptQuestions;
    if (keptNotes.isEmpty &&
        _draftSummaryController.text.trim().isEmpty &&
        keptQuestions.isEmpty) {
      setState(() => _inlineError = 'Keep at least one study note or question before saving.');
      return;
    }

    setState(() {
      _saving = true;
      _inlineError = null;
    });

    try {
      final quizRepo = ref.read(quizRepositoryProvider);
      final guideRepo = ref.read(studyGuideRepositoryProvider);
      final quizzes = ref.read(teacherQuizzesProvider).valueOrNull ?? const <Quiz>[];

      String targetQuizId;
      String targetCategory;

      if (_targetQuizId == null || _targetQuizId == _newQuizSentinel) {
        final newTitle = _newQuizTitleController.text.trim().isNotEmpty
            ? _newQuizTitleController.text.trim()
            : title;
        final created = await quizRepo.createQuiz(
          teacherId: user.id,
          teacherName: user.displayName,
          title: newTitle,
          description: _draftSummaryController.text.trim(),
          category: _newQuizCategory,
          timeLimitSec: 180,
          isPublished: false,
        );
        targetQuizId = created.id;
        targetCategory = created.category;
      } else {
        targetQuizId = _targetQuizId!;
        final matched = quizzes.where((q) => q.id == targetQuizId).firstOrNull;
        targetCategory = matched?.category ?? _newQuizCategory;
      }

      if (keptQuestions.isNotEmpty) {
        await quizRepo.addQuizQuestions(
          targetQuizId,
          [for (final q in keptQuestions) q.copyWith(category: targetCategory)],
        );
      }

      final now = DateTime.now();
      final guide = StudyGuide(
        id: '',
        ownerId: user.id,
        quizId: targetQuizId,
        title: title,
        sourceLabel: _sourceLabel,
        summaryMd: _draftSummaryController.text.trim(),
        notes: keptNotes,
        citations: draft.citations,
        providerMode: draft.providerMode,
        isPublished: _publishTeacherGuide,
        isLocalOnly: false,
        createdAt: now,
        updatedAt: now,
      );
      await guideRepo.saveGuide(guide);

      ref.invalidate(teacherQuizzesProvider);
      ref.invalidate(quizQuestionsProvider(targetQuizId));
      ref.invalidate(userStudyGuidesProvider);

      if (!mounted) return;
      setState(() {
        _saving = false;
        _draft = null;
        _activeTab = _ForgeTab.savedTomes;
        _successBanner = keptQuestions.isEmpty
            ? 'Saved "${guide.title}" study notes!'
            : 'Saved ${keptQuestions.length} ${keptQuestions.length == 1 ? 'question' : 'questions'} and "${guide.title}" Study Tome!';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _inlineError = 'Could not save Study Pack: $e';
      });
    }
  }

  Future<void> _saveForStudent({required bool launchPractice}) async {
    final draft = _draft;
    final user = ref.read(authProvider).user;
    if (draft == null || user == null) return;

    final title = _draftTitleController.text.trim();
    if (title.isEmpty) {
      setState(() => _inlineError = 'Give your Study Tome a title before saving.');
      return;
    }

    final keptQuestions = _keptQuestions;
    if (launchPractice && keptQuestions.isEmpty) {
      setState(() => _inlineError = 'Select at least one question to start Solo Practice.');
      return;
    }

    setState(() {
      _saving = true;
      _inlineError = null;
    });

    try {
      final now = DateTime.now();
      final guide = StudyGuide(
        id: '',
        ownerId: user.id,
        quizId: null,
        title: title,
        sourceLabel: _sourceLabel,
        summaryMd: _draftSummaryController.text.trim(),
        notes: _keptNotes,
        citations: draft.citations,
        providerMode: draft.providerMode,
        isPublished: false,
        isLocalOnly: true,
        practiceQuestions: keptQuestions,
        createdAt: now,
        updatedAt: now,
      );

      final saved = await ref.read(localStudyGuideRepositoryProvider).saveGuide(guide);
      ref.invalidate(userStudyGuidesProvider);

      if (!mounted) return;
      setState(() {
        _saving = false;
        _draft = null;
        _activeTab = _ForgeTab.savedTomes;
        _successBanner = 'Saved "${saved.title}" locally on this device!';
      });

      if (launchPractice) {
        _launchStudentPractice(saved);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _inlineError = 'Could not save local Study Tome: $e';
      });
    }
  }

  void _launchStudentPractice(StudyGuide guide) {
    if (guide.practiceQuestions.isEmpty) return;
    ref.read(activeStudentQuizProvider.notifier).state = null;
    ref.read(activeCustomPracticeProvider.notifier).state = (
      title: guide.title,
      questions: guide.practiceQuestions,
    );
    if (widget.onStartSoloPractice != null) {
      widget.onStartSoloPractice!.call();
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    final user = ref.watch(authProvider).user;
    final isTeacher = user?.isTeacher ?? false;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const PixelSpriteIcon(PixelSprite.spark, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'AI Study Forge',
                overflow: TextOverflow.ellipsis,
                style: PixelTheme.displayStyle(16, color: tokens.onPrimary),
              ),
            ),
          ],
        ),
        actions: const [PixelHudActions()],
      ),
      body: PixelResponsiveContainer(
        maxWidth: 960,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildEngineHudBar(tokens),
            const SizedBox(height: 14),
            if (_successBanner != null) ...[
              PixelPanel(
                color: tokens.success.withValues(alpha: 0.14),
                borderColor: tokens.success,
                shadowOffset: const Offset(2, 2),
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    const PixelSpriteIcon(PixelSprite.check, size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _successBanner!,
                        style: PixelTheme.bodyStyle(
                          13,
                          color: tokens.ink,
                          weight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (_draft != null)
              _buildDraftReviewEditor(tokens, isTeacher: isTeacher)
            else ...[
              _buildTabBar(tokens),
              const SizedBox(height: 16),
              if (_inlineError != null) ...[
                _buildInlineErrorPanel(tokens, _inlineError!),
                const SizedBox(height: 12),
              ],
              if (_generationError != null) ...[
                _buildGenerationErrorPanel(tokens, _generationError!),
                const SizedBox(height: 12),
              ],
              switch (_activeTab) {
                _ForgeTab.aiGenerate => _buildAiGenerateTab(tokens),
                _ForgeTab.notebookLm => _buildNotebookLmTab(tokens),
                _ForgeTab.savedTomes => _buildSavedTomesTab(tokens, isTeacher: isTeacher),
              },
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEngineHudBar(PixelThemeTokens tokens) {
    final mode = ref.watch(aiModeProvider);
    final isCloud = ref.watch(isSupabaseConfiguredProvider);
    final quotaAsync = ref.watch(aiQuotaStatusProvider);
    final byok = ref.watch(byokConfigProvider).valueOrNull;

    String statusLabel;
    Color badgeColor = tokens.gold;
    Color badgeText = tokens.onGold;

    switch (mode) {
      case AiMode.freePlan:
        if (!isCloud) {
          statusLabel = 'FREE PLAN · DEMO MODE';
          badgeColor = tokens.surfaceAlt;
          badgeText = tokens.mutedInk;
        } else {
          final quota = quotaAsync.valueOrNull;
          if (quota == null) {
            statusLabel = 'FREE PLAN';
          } else if (!quota.freePlanEnabled) {
            statusLabel = 'FREE PLAN · PAUSED';
            badgeColor = tokens.danger;
            badgeText = Colors.white;
          } else {
            statusLabel = 'FREE PLAN · ${quota.remainingToday}/${quota.perUserDailyLimit} LEFT';
          }
        }
      case AiMode.byokGemini:
        final ready = byok?.provider == ByokProvider.gemini && (byok?.hasKey ?? false);
        statusLabel = ready ? 'GEMINI BYOK · READY' : 'GEMINI BYOK · NO KEY';
        badgeColor = ready ? tokens.success : tokens.surfaceAlt;
        badgeText = ready ? Colors.white : tokens.ink;
      case AiMode.byokOpenRouter:
        final ready = byok?.provider == ByokProvider.openRouter && (byok?.hasKey ?? false);
        statusLabel = ready ? 'OPENROUTER BYOK · READY' : 'OPENROUTER BYOK · NO KEY';
        badgeColor = ready ? tokens.success : tokens.surfaceAlt;
        badgeText = ready ? Colors.white : tokens.ink;
      case AiMode.notebookLmImport:
        statusLabel = 'NOTEBOOKLM · \$0';
        badgeColor = tokens.surfaceAlt;
        badgeText = tokens.ink;
    }

    return PixelPanel(
      color: tokens.surface,
      shadowOffset: const Offset(2, 2),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          PixelBadge(
            compact: true,
            color: badgeColor,
            textColor: badgeText,
            leading: const PixelSpriteIcon(PixelSprite.key, size: 14),
            label: statusLabel,
          ),
          PixelButton(
            key: const Key('forge_settings_button'),
            label: 'AI Settings',
            compact: true,
            variant: PixelButtonVariant.outline,
            icon: const PixelSpriteIcon(PixelSprite.key, size: 16),
            onPressed: () => showAiSettingsDialog(context),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBar(PixelThemeTokens tokens) {
    return Row(
      children: [
        Expanded(
          child: _ForgeTabButton(
            key: const Key('forge_tab_ai'),
            label: 'AI Forge',
            sprite: PixelSprite.spark,
            selected: _activeTab == _ForgeTab.aiGenerate,
            onTap: () => setState(() {
              _activeTab = _ForgeTab.aiGenerate;
              _inlineError = null;
            }),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ForgeTabButton(
            key: const Key('forge_tab_notebooklm'),
            label: 'NotebookLM',
            sprite: PixelSprite.scroll,
            selected: _activeTab == _ForgeTab.notebookLm,
            onTap: () => setState(() {
              _activeTab = _ForgeTab.notebookLm;
              _inlineError = null;
            }),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ForgeTabButton(
            key: const Key('forge_tab_tomes'),
            label: 'My Tomes',
            sprite: PixelSprite.tome,
            selected: _activeTab == _ForgeTab.savedTomes,
            onTap: () => setState(() {
              _activeTab = _ForgeTab.savedTomes;
              _inlineError = null;
            }),
          ),
        ),
      ],
    );
  }

  Widget _buildInlineErrorPanel(PixelThemeTokens tokens, String message) {
    return Semantics(
      liveRegion: true,
      child: PixelPanel(
        color: tokens.danger.withValues(alpha: 0.12),
        borderColor: tokens.danger,
        shadowOffset: Offset.zero,
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PixelSpriteIcon(PixelSprite.cross, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: PixelTheme.bodyStyle(13, color: tokens.danger, weight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGenerationErrorPanel(PixelThemeTokens tokens, AiGenerationException error) {
    return Semantics(
      liveRegion: true,
      child: PixelPanel(
        key: const Key('forge_error_banner'),
        color: tokens.danger.withValues(alpha: 0.12),
        borderColor: tokens.danger,
        shadowOffset: const Offset(2, 2),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const PixelSpriteIcon(PixelSprite.cross, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    error.message,
                    style: PixelTheme.bodyStyle(
                      13,
                      color: tokens.danger,
                      weight: FontWeight.w700,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                if (error.canSwitchToByok || error.code == AiErrorCode.notConfigured)
                  PixelButton(
                    key: const Key('forge_error_byok_button'),
                    label: 'Open AI Settings (BYOK)',
                    compact: true,
                    variant: PixelButtonVariant.gold,
                    onPressed: () => showAiSettingsDialog(context),
                  ),
                PixelButton(
                  key: const Key('forge_error_notebooklm_button'),
                  label: 'Use NotebookLM (\$0)',
                  compact: true,
                  variant: PixelButtonVariant.outline,
                  onPressed: () => setState(() {
                    _activeTab = _ForgeTab.notebookLm;
                    _generationError = null;
                  }),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAiGenerateTab(PixelThemeTokens tokens) {
    final maxChars = ref.watch(activeAiAdapterProvider)?.maxInputChars ??
        NotebookLmImportService.freePlanMaxSourceChars;
    final charCount = _sourceController.text.trim().length;

    return PixelPanel(
      color: tokens.surface,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Forge a Study Pack or Party Deck',
            style: PixelTheme.displayStyle(15, color: tokens.ink),
          ),
          const SizedBox(height: 6),
          Text(
            'Every generated question is reviewed by you before saving. You will always see a Pre-Send Preview before anything leaves this device.',
            style: PixelTheme.bodyStyle(13, color: tokens.mutedInk, height: 1.4),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              PixelButton(
                key: const Key('forge_mode_study_pack'),
                label: 'Study Pack (Notes / PDF)',
                compact: true,
                variant: _generationMode == GenerationMode.studyPack
                    ? PixelButtonVariant.primary
                    : PixelButtonVariant.outline,
                onPressed: _generating
                    ? null
                    : () => setState(() => _generationMode = GenerationMode.studyPack),
              ),
              PixelButton(
                key: const Key('forge_mode_party_deck'),
                label: 'Party Deck (Topic)',
                compact: true,
                variant: _generationMode == GenerationMode.partyDeck
                    ? PixelButtonVariant.primary
                    : PixelButtonVariant.outline,
                onPressed: _generating
                    ? null
                    : () => setState(() => _generationMode = GenerationMode.partyDeck),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_generationMode == GenerationMode.studyPack) ...[
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                PixelButton(
                  key: const Key('forge_upload_button'),
                  label: 'Upload .txt / .md / .pdf',
                  compact: true,
                  variant: PixelButtonVariant.secondary,
                  icon: const PixelSpriteIcon(PixelSprite.upload, size: 16),
                  onPressed: _generating ? null : _pickSourceFile,
                ),
                PixelBadge(
                  compact: true,
                  color: tokens.surfaceAlt,
                  textColor: tokens.ink,
                  label: _sourceLabel,
                ),
              ],
            ),
            const SizedBox(height: 12),
            PixelTextField(
              key: const Key('forge_source_field'),
              controller: _sourceController,
              maxLines: 7,
              labelText: 'Study Material (min 200 chars)',
              hintText: 'Paste lecture notes, a chapter summary, or upload a document above...',
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 6),
            Text(
              '$charCount / $maxChars characters',
              style: PixelTheme.bodyStyle(
                12,
                color: charCount > maxChars ? tokens.danger : tokens.mutedInk,
                weight: FontWeight.w600,
              ),
            ),
          ] else ...[
            PixelTextField(
              key: const Key('forge_topic_field'),
              controller: _topicController,
              maxLines: 2,
              labelText: 'Game Night Topic (3–120 chars)',
              hintText: 'e.g. Space Exploration, 90s Video Games, Malaysian Street Food',
            ),
            const SizedBox(height: 12),
            Text(
              'Difficulty',
              style: PixelTheme.displayStyle(11, color: tokens.mutedInk),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final diff in PartyDifficulty.values)
                  PixelButton(
                    label: diff.name.toUpperCase(),
                    compact: true,
                    variant: _partyDifficulty == diff
                        ? PixelButtonVariant.gold
                        : PixelButtonVariant.outline,
                    onPressed: _generating
                        ? null
                        : () => setState(() => _partyDifficulty = diff),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Text(
            'Questions to Generate',
            style: PixelTheme.displayStyle(11, color: tokens.mutedInk),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final count in const [3, 5, 8, 10, 12, 15])
                PixelButton(
                  label: '$count',
                  compact: true,
                  variant: _questionCount == count
                      ? PixelButtonVariant.primary
                      : PixelButtonVariant.outline,
                  onPressed: _generating ? null : () => setState(() => _questionCount = count),
                ),
            ],
          ),
          const SizedBox(height: 18),
          PixelButton(
            key: const Key('forge_generate_button'),
            label: _generating ? 'Forging Study Pack...' : 'Preview & Generate',
            variant: PixelButtonVariant.gold,
            icon: const PixelSpriteIcon(PixelSprite.spark, size: 18),
            isLoading: _generating,
            expand: true,
            onPressed: _generating ? null : _startAiGenerationFlow,
          ),
        ],
      ),
    );
  }

  Widget _buildNotebookLmTab(PixelThemeTokens tokens) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PixelPanel(
          color: tokens.surface,
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const PixelSpriteIcon(PixelSprite.scroll, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Step 1: Ask NotebookLM (Zero API Cost)',
                      style: PixelTheme.displayStyle(14, color: tokens.ink),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Copy our structured prompt into Google NotebookLM (or any study assistant). It generates grounded summary notes, verbatim source quotes, and 4-option MCQs with zero API fees.',
                style: PixelTheme.bodyStyle(13, color: tokens.mutedInk, height: 1.45),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  PixelButton(
                    key: const Key('nlm_copy_prompt_button'),
                    label: 'Copy Companion Prompt',
                    variant: PixelButtonVariant.gold,
                    compact: true,
                    onPressed: () {
                      Clipboard.setData(
                        const ClipboardData(
                          text: NotebookLmImportService.companionPromptTemplate,
                        ),
                      );
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('NotebookLM prompt copied to clipboard!')),
                      );
                    },
                  ),
                  PixelButton(
                    label: _showPromptPreview ? 'Hide Prompt' : 'View Prompt',
                    variant: PixelButtonVariant.outline,
                    compact: true,
                    onPressed: () => setState(() => _showPromptPreview = !_showPromptPreview),
                  ),
                ],
              ),
              if (_showPromptPreview) ...[
                const SizedBox(height: 12),
                PixelPanel(
                  color: tokens.surfaceAlt,
                  shadowOffset: Offset.zero,
                  padding: const EdgeInsets.all(12),
                  child: SelectableText(
                    NotebookLmImportService.companionPromptTemplate,
                    style: PixelTheme.bodyStyle(12, color: tokens.ink, height: 1.4),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        PixelPanel(
          color: tokens.surface,
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Step 2: Paste Output & Parse',
                style: PixelTheme.displayStyle(14, color: tokens.ink),
              ),
              const SizedBox(height: 8),
              Text(
                'Supports raw JSON, fenced ```json``` blocks, JSON question arrays, or structured Markdown.',
                style: PixelTheme.bodyStyle(13, color: tokens.mutedInk),
              ),
              const SizedBox(height: 12),
              PixelTextField(
                key: const Key('nlm_paste_field'),
                controller: _nlmController,
                maxLines: 8,
                labelText: 'NotebookLM Response',
                hintText: 'Paste the JSON or Markdown output from NotebookLM here...',
              ),
              const SizedBox(height: 14),
              PixelButton(
                key: const Key('nlm_parse_button'),
                label: 'Parse Study Pack',
                variant: PixelButtonVariant.primary,
                icon: const PixelSpriteIcon(PixelSprite.tome, size: 18),
                expand: true,
                onPressed: _parseNotebookLmOutput,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSavedTomesTab(PixelThemeTokens tokens, {required bool isTeacher}) {
    final guidesAsync = ref.watch(userStudyGuidesProvider);

    return guidesAsync.when(
      loading: () => const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: CircularProgressIndicator(),
        ),
      ),
      error: (err, _) => PixelStateBanner(
        icon: const PixelSpriteIcon(PixelSprite.cross, size: 40),
        title: 'Could Not Load Tomes',
        message: '$err',
        action: PixelButton(
          label: 'Retry',
          onPressed: () => ref.invalidate(userStudyGuidesProvider),
        ),
      ),
      data: (guides) {
        if (guides.isEmpty) {
          return PixelStateBanner(
            icon: const PixelSpriteIcon(PixelSprite.tome, size: 48),
            title: 'No Study Tomes Yet',
            message: isTeacher
                ? 'Generate a Study Pack or import from NotebookLM to attach a Study Tome to your quizzes.'
                : 'Forge or import a Study Pack to save a local Study Tome and practice solo anytime.',
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final guide in guides)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _SavedTomeCard(
                  guide: guide,
                  isTeacher: isTeacher,
                  onRead: () => _openStudyTome(guide),
                  onPractice: !isTeacher && guide.practiceQuestions.isNotEmpty
                      ? () => _launchStudentPractice(guide)
                      : null,
                  onTogglePublish: isTeacher && guide.quizId != null
                      ? () => _toggleTeacherPublish(guide)
                      : null,
                  onDelete: () => _deleteGuide(guide, isTeacher: isTeacher),
                ),
              ),
          ],
        );
      },
    );
  }

  void _openStudyTome(StudyGuide guide) {
    final router = GoRouter.maybeOf(context);
    final canPractice = guide.isLocalOnly &&
        guide.practiceQuestions.isNotEmpty &&
        widget.onStartSoloPractice != null;

    if (router != null) {
      router.push(
        '/study-tome',
        extra: StudyTomeRouteArgs(
          guide: guide,
          onStartSoloPractice: canPractice
              ? () {
                  router.pop();
                  _launchStudentPractice(guide);
                }
              : null,
        ),
      );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (viewerCtx) => StudyGuideViewerView(
          guide: guide,
          onStartSoloPractice: canPractice
              ? () {
                  Navigator.of(viewerCtx).pop();
                  _launchStudentPractice(guide);
                }
              : null,
        ),
      ),
    );
  }

  Future<void> _toggleTeacherPublish(StudyGuide guide) async {
    try {
      await ref.read(studyGuideRepositoryProvider).saveGuide(
            guide.copyWith(isPublished: !guide.isPublished),
          );
      ref.invalidate(userStudyGuidesProvider);
    } catch (e) {
      if (mounted) {
        setState(() => _inlineError = 'Could not update publish status: $e');
      }
    }
  }

  Future<void> _deleteGuide(StudyGuide guide, {required bool isTeacher}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Delete Study Tome?',
          style: PixelTheme.displayStyle(15, color: ctx.pixel.ink),
        ),
        content: Text(
          'Remove "${guide.title}"?',
          style: PixelTheme.bodyStyle(14, color: ctx.pixel.ink),
        ),
        actions: [
          PixelButton(
            label: 'Cancel',
            compact: true,
            variant: PixelButtonVariant.outline,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          PixelButton(
            label: 'Delete',
            compact: true,
            variant: PixelButtonVariant.danger,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final repo = isTeacher
        ? ref.read(studyGuideRepositoryProvider)
        : ref.read(localStudyGuideRepositoryProvider);
    await repo.deleteGuide(guide.id);
    ref.invalidate(userStudyGuidesProvider);
  }

  Widget _buildDraftReviewEditor(PixelThemeTokens tokens, {required bool isTeacher}) {
    final draft = _draft!;
    final quizzes = ref.watch(teacherQuizzesProvider).valueOrNull ?? const <Quiz>[];
    final keptQuestionCount = _keptQuestions.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const PixelSpriteIcon(PixelSprite.tome, size: 22),
                const SizedBox(width: 8),
                Text(
                  'Review Study Pack',
                  style: PixelTheme.displayStyle(16, color: tokens.primary),
                ),
              ],
            ),
            PixelButton(
              label: 'Back to Input',
              compact: true,
              variant: PixelButtonVariant.outline,
              onPressed: _saving ? null : () => setState(() => _draft = null),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_inlineError != null) ...[
          _buildInlineErrorPanel(tokens, _inlineError!),
          const SizedBox(height: 12),
        ],
        if (draft.warnings.isNotEmpty) ...[
          PixelPanel(
            key: const Key('draft_warnings_panel'),
            color: tokens.gold.withValues(alpha: 0.16),
            borderColor: tokens.gold,
            shadowOffset: Offset.zero,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Builder(
                  builder: (_) {
                    final droppedQuestions = draft.warnings
                        .where((w) => w.startsWith('Question '))
                        .length;
                    final header = droppedQuestions > 0
                        ? 'Parser Notices · $droppedQuestions ${droppedQuestions == 1 ? 'question was' : 'questions were'} dropped'
                        : 'Parser Notices (${draft.warnings.length})';
                    return Text(
                      header,
                      style: PixelTheme.displayStyle(11, color: tokens.ink),
                    );
                  },
                ),
                const SizedBox(height: 6),
                for (final w in draft.warnings)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      '• $w',
                      style: PixelTheme.bodyStyle(12, color: tokens.ink),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        PixelPanel(
          color: tokens.surface,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PixelTextField(
                key: const Key('draft_title_field'),
                controller: _draftTitleController,
                labelText: 'Study Tome Title',
              ),
              const SizedBox(height: 12),
              PixelTextField(
                key: const Key('draft_summary_field'),
                controller: _draftSummaryController,
                maxLines: 3,
                labelText: 'Summary',
              ),
            ],
          ),
        ),
        if (draft.notes.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text(
            'Study Notes (${_keptNotes.length}/${draft.notes.length} selected)',
            style: PixelTheme.displayStyle(14, color: tokens.ink),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < draft.notes.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: PixelPanel(
                color: _selectedNotes[i]
                    ? tokens.surface
                    : tokens.surfaceAlt.withValues(alpha: 0.5),
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CheckboxListTile(
                      value: _selectedNotes[i],
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        draft.notes[i].heading.isNotEmpty
                            ? draft.notes[i].heading
                            : 'Study Note ${i + 1}',
                        style: PixelTheme.displayStyle(12, color: tokens.ink),
                      ),
                      subtitle: Text(
                        draft.notes[i].body,
                        style: PixelTheme.bodyStyle(13, color: tokens.ink, height: 1.4),
                      ),
                      onChanged: (v) => setState(() => _selectedNotes[i] = v ?? false),
                    ),
                    if (draft.notes[i].sourceQuote != null &&
                        draft.notes[i].sourceQuote!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 12, top: 4),
                        child: Text(
                          'Quote: "${draft.notes[i].sourceQuote!}"',
                          style: PixelTheme.bodyStyle(12, color: tokens.mutedInk),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
        if (draft.questions.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text(
            'Generated Questions ($keptQuestionCount/${draft.questions.length} selected)',
            style: PixelTheme.displayStyle(14, color: tokens.ink),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < draft.questions.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _DraftQuestionCard(
                index: i,
                question: draft.questions[i],
                selected: _selectedQuestions[i],
                onToggle: (v) => setState(() => _selectedQuestions[i] = v),
              ),
            ),
        ],
        const SizedBox(height: 16),
        if (isTeacher)
          _buildTeacherSavePanel(tokens, quizzes, keptQuestionCount)
        else
          _buildStudentSavePanel(tokens, keptQuestionCount),
      ],
    );
  }

  Widget _buildTeacherSavePanel(
    PixelThemeTokens tokens,
    List<Quiz> quizzes,
    int keptQuestionCount,
  ) {
    final validTargetIds = {for (final q in quizzes) q.id, _newQuizSentinel};
    final effectiveTarget =
        validTargetIds.contains(_targetQuizId) ? _targetQuizId! : _newQuizSentinel;

    return PixelPanel(
      color: tokens.surfaceAlt,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Save to Class Quiz',
            style: PixelTheme.displayStyle(14, color: tokens.ink),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: effectiveTarget,
            decoration: const InputDecoration(labelText: 'Target Quiz'),
            items: [
              for (final q in quizzes)
                DropdownMenuItem(
                  value: q.id,
                  child: Text(
                    '${q.title} (${q.isPublished ? q.joinCode : 'Draft'})',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              const DropdownMenuItem(
                value: _newQuizSentinel,
                child: Text('+ Create new draft quiz'),
              ),
            ],
            onChanged: _saving
                ? null
                : (v) => setState(() => _targetQuizId = v ?? _newQuizSentinel),
          ),
          if (effectiveTarget == _newQuizSentinel) ...[
            const SizedBox(height: 10),
            PixelTextField(
              controller: _newQuizTitleController,
              isDense: true,
              labelText: 'New Draft Quiz Title',
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _newQuizCategory,
              decoration: const InputDecoration(labelText: 'Category'),
              items: [
                for (final c in _categories)
                  DropdownMenuItem(value: c, child: Text(c)),
              ],
              onChanged: _saving
                  ? null
                  : (v) => setState(() => _newQuizCategory = v ?? _categories.first),
            ),
          ],
          const SizedBox(height: 8),
          CheckboxListTile(
            key: const Key('draft_publish_checkbox'),
            value: _publishTeacherGuide,
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(
              'Publish Study Tome for students joining this quiz',
              style: PixelTheme.bodyStyle(13, color: tokens.ink, weight: FontWeight.w600),
            ),
            subtitle: Text(
              'Students can read the summary and notes on the briefing card without seeing answer keys.',
              style: PixelTheme.bodyStyle(12, color: tokens.mutedInk),
            ),
            onChanged: _saving
                ? null
                : (v) => setState(() => _publishTeacherGuide = v ?? false),
          ),
          const SizedBox(height: 12),
          PixelButton(
            key: const Key('draft_save_teacher_button'),
            label: keptQuestionCount == 0
                ? 'Save study notes only'
                : 'Save $keptQuestionCount ${keptQuestionCount == 1 ? 'Q' : 'Qs'} & Study Tome',
            variant: PixelButtonVariant.gold,
            icon: const PixelSpriteIcon(PixelSprite.check, size: 18),
            isLoading: _saving,
            expand: true,
            onPressed: _saving ? null : _saveForTeacher,
          ),
        ],
      ),
    );
  }

  Widget _buildStudentSavePanel(PixelThemeTokens tokens, int keptQuestionCount) {
    return PixelPanel(
      color: tokens.surfaceAlt,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Save Solo Study Tome',
            style: PixelTheme.displayStyle(14, color: tokens.ink),
          ),
          const SizedBox(height: 6),
          Text(
            'Student study tomes stay strictly on this device for solo practice and never modify class quizzes or official leaderboards.',
            style: PixelTheme.bodyStyle(12, color: tokens.mutedInk, height: 1.4),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              PixelButton(
                key: const Key('draft_save_student_button'),
                label: 'Save Local Tome',
                variant: PixelButtonVariant.outline,
                isLoading: _saving,
                onPressed: _saving ? null : () => _saveForStudent(launchPractice: false),
              ),
              if (keptQuestionCount > 0)
                PixelButton(
                  key: const Key('draft_save_and_practice_button'),
                  label: 'Save & Start Solo Practice ($keptQuestionCount Qs)',
                  variant: PixelButtonVariant.gold,
                  icon: const PixelSpriteIcon(PixelSprite.scroll, size: 18),
                  isLoading: _saving,
                  onPressed: _saving ? null : () => _saveForStudent(launchPractice: true),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ForgeTabButton extends StatelessWidget {
  const _ForgeTabButton({
    super.key,
    required this.label,
    required this.sprite,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final PixelSprite sprite;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    return Semantics(
      button: true,
      selected: selected,
      child: PixelPanel(
        onTap: onTap,
        color: selected ? tokens.primary : tokens.surface,
        borderColor: tokens.border,
        shadowOffset: selected ? const Offset(2, 2) : const Offset(4, 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 28),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              PixelSpriteIcon(sprite, size: 16),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PixelTheme.displayStyle(
                    11,
                    color: selected ? tokens.onPrimary : tokens.ink,
                    weight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewRow extends StatelessWidget {
  const _PreviewRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 96,
          child: Text(
            label,
            style: PixelTheme.displayStyle(10, color: tokens.mutedInk),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: PixelTheme.bodyStyle(13, color: tokens.ink, weight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

class _DraftQuestionCard extends StatelessWidget {
  const _DraftQuestionCard({
    required this.index,
    required this.question,
    required this.selected,
    required this.onToggle,
  });

  final int index;
  final Question question;
  final bool selected;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    return PixelPanel(
      color: selected ? tokens.surface : tokens.surfaceAlt.withValues(alpha: 0.5),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CheckboxListTile(
            value: selected,
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(
              'Q${index + 1}: ${question.text}',
              style: PixelTheme.bodyStyle(14, color: tokens.ink, weight: FontWeight.w700),
            ),
            onChanged: (v) => onToggle(v ?? false),
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < question.options.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  if (i == question.correctIndex)
                    const PixelSpriteIcon(PixelSprite.check, size: 15)
                  else
                    Icon(
                      Icons.radio_button_unchecked,
                      size: 15,
                      color: tokens.mutedInk,
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${String.fromCharCode(65 + i)}. ${question.options[i]}',
                      style: PixelTheme.bodyStyle(
                        13,
                        color: i == question.correctIndex ? tokens.success : tokens.ink,
                        weight: i == question.correctIndex ? FontWeight.w700 : FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (question.explanation.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Explanation: ${question.explanation}',
              style: PixelTheme.bodyStyle(12, color: tokens.mutedInk),
            ),
          ],
        ],
      ),
    );
  }
}

class _SavedTomeCard extends StatelessWidget {
  const _SavedTomeCard({
    required this.guide,
    required this.isTeacher,
    required this.onRead,
    required this.onDelete,
    this.onPractice,
    this.onTogglePublish,
  });

  final StudyGuide guide;
  final bool isTeacher;
  final VoidCallback onRead;
  final VoidCallback onDelete;
  final VoidCallback? onPractice;
  final VoidCallback? onTogglePublish;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    return PixelPanel(
      color: tokens.surface,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const PixelSpriteIcon(PixelSprite.tome, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  guide.title,
                  style: PixelTheme.displayStyle(14, color: tokens.ink),
                ),
              ),
              IconButton(
                tooltip: 'Delete Study Tome',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: Icon(Icons.delete_outline, color: tokens.danger, size: 20),
                onPressed: onDelete,
              ),
            ],
          ),
          if (guide.summaryMd.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              guide.summaryMd,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: PixelTheme.bodyStyle(13, color: tokens.mutedInk),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PixelBadge(
                compact: true,
                color: tokens.surfaceAlt,
                textColor: tokens.ink,
                label: studyProviderBadgeLabel(guide.providerMode),
              ),
              PixelBadge(
                compact: true,
                color: guide.isLocalOnly
                    ? tokens.gold
                    : (guide.isPublished ? tokens.success : tokens.surfaceAlt),
                textColor: guide.isLocalOnly
                    ? tokens.onGold
                    : (guide.isPublished ? Colors.white : tokens.ink),
                label: guide.isLocalOnly
                    ? 'Local Solo Tome'
                    : (guide.isPublished ? 'Published' : 'Draft'),
              ),
              if (guide.notes.isNotEmpty)
                PixelBadge(
                  compact: true,
                  color: tokens.surfaceAlt,
                  textColor: tokens.ink,
                  label: '${guide.notes.length} notes',
                ),
            ],
          ),
          const Divider(height: 20),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PixelButton(
                label: 'Read Tome',
                compact: true,
                variant: PixelButtonVariant.primary,
                onPressed: onRead,
              ),
              if (onPractice != null)
                PixelButton(
                  label: 'Practice (${guide.practiceQuestions.length} Qs)',
                  compact: true,
                  variant: PixelButtonVariant.gold,
                  onPressed: onPractice,
                ),
              if (onTogglePublish != null)
                PixelButton(
                  label: guide.isPublished ? 'Unpublish' : 'Publish',
                  compact: true,
                  variant: PixelButtonVariant.outline,
                  onPressed: onTogglePublish,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
