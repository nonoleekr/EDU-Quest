import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:uuid/uuid.dart';

import '../app/router.dart';
import '../models/question.dart';
import '../models/quiz.dart';
import '../models/quiz_attempt.dart';
import '../providers/attempts_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/profile_provider.dart';
import '../providers/quiz_providers.dart';
import '../providers/repository_providers.dart';
import '../providers/selected_category_provider.dart';
import '../services/browser_leave_guard.dart';
import '../services/chiptune_sfx_service.dart';
import '../services/option_shuffle_service.dart';
import '../services/quiz_session_service.dart';
import '../services/scoring_service.dart';
import '../theme/pixel_theme.dart';
import '../utils/format.dart';
import '../widgets/pixel/pixel_badge.dart';
import '../widgets/pixel/pixel_button.dart';
import '../widgets/pixel/pixel_option_tile.dart';
import '../widgets/pixel/pixel_panel.dart';
import '../widgets/pixel/pixel_progress_bar.dart';
import '../widgets/pixel/pixel_responsive.dart';
import '../widgets/pixel/pixel_sprites.dart';
import '../widgets/pixel/pixel_text_field.dart';
import 'ai/study_guide_viewer_view.dart';

/// --- VIEW 2: RPG BATTLE QUIZ MODULE ---
/// Supports Teacher-assigned quizzes (with pre-quiz briefing, free back/next
/// navigation, neutral selection state, and server/RPC grading) as well as
/// Offline Solo Practice quizzes from the Hive question bank.
class QuizView extends ConsumerStatefulWidget {
  const QuizView({
    super.key,
    this.onExitToHome,
    this.showCategoryPicker = false,
  });

  final VoidCallback? onExitToHome;

  /// When `true` (used by the Student navigation shell), opening the Quiz tab
  /// without an active teacher quiz, custom practice deck, or explicit Start
  /// Quiz action displays a category picker instead of auto-starting a timer.
  final bool showCategoryPicker;

  @override
  ConsumerState<QuizView> createState() => _QuizViewState();
}

class _QuizViewState extends ConsumerState<QuizView> {
  StudentQuizBundle? _assignedBundle;
  List<Question> _questions = const [];
  List<List<int>> _optionOrders = const [];
  List<int?> _selectedIndexes = const [];
  int _currentQuestionIndex = 0;
  bool _isAnswered = false;
  bool _awaitingCategoryPick = false;
  bool _awaitingBriefingStart = false;
  bool _quizFinished = false;
  bool _submitting = false;
  ScoreResult? _result;
  List<QuestionReview> _reviews = const [];
  int _xpEarned = 0;
  bool _isGraded = true;
  String? _submitError;

  final _pickerJoinCodeController = TextEditingController();
  bool _pickerJoining = false;
  String? _pickerJoinError;

  /// One per run of an assigned quiz, so "Send Again" is not a second attempt.
  String _submissionId = '';
  int _secondsRemaining = QuizSessionService.timeLimitSeconds;
  Timer? _timer;
  String _sessionCategory = 'Mixed';
  BuildContext? _blankWarningDialogContext;

  bool get _isAssignedQuiz => _assignedBundle != null;

  @override
  void initState() {
    super.initState();
    _startNewSession();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pickerJoinCodeController.dispose();
    BrowserLeaveGuard.setEnabled(false);
    super.dispose();
  }

  void _setQuizInProgress(bool active) {
    BrowserLeaveGuard.setEnabled(active);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(quizInProgressProvider.notifier).state = active;
      }
    });
  }

  List<List<int>> _buildOptionOrders(List<Question> questions, String attemptSeed) {
    return [
      for (var i = 0; i < questions.length; i++)
        OptionShuffleService.buildDisplayOrder(
          questions[i].options,
          seed: OptionShuffleService.seedFromStrings([
            attemptSeed,
            questions[i].id,
            '$i',
          ]),
        ),
    ];
  }

  List<int> _orderForQuestion(int index) {
    if (index >= 0 && index < _optionOrders.length) {
      return _optionOrders[index];
    }
    final count = (index >= 0 && index < _questions.length)
        ? _questions[index].options.length
        : 0;
    return [for (var i = 0; i < count; i++) i];
  }

  String? _displayLetterFor(int questionIndex, int? originalOptionIndex) {
    if (originalOptionIndex == null) return null;
    final order = _orderForQuestion(questionIndex);
    final displayIdx = order.indexOf(originalOptionIndex);
    if (displayIdx < 0) return null;
    return String.fromCharCode(65 + displayIdx);
  }

  void _startNewSession({bool forceStartSolo = false, String? overrideCategory}) {
    final assigned = ref.read(activeStudentQuizProvider);
    _timer?.cancel();
    final attemptSeed = const Uuid().v4();

    if (assigned != null) {
      setState(() {
        _assignedBundle = assigned;
        _submissionId = attemptSeed;
        _sessionCategory = assigned.quiz.category;
        _questions = assigned.questions;
        _optionOrders = _buildOptionOrders(assigned.questions, attemptSeed);
        _selectedIndexes = List<int?>.filled(assigned.questions.length, null);
        _currentQuestionIndex = 0;
        _isAnswered = false;
        _awaitingCategoryPick = false;
        _awaitingBriefingStart = true;
        _quizFinished = false;
        _submitting = false;
        _result = null;
        _reviews = const [];
        _xpEarned = 0;
        _isGraded = true;
        _submitError = null;
        _secondsRemaining = assigned.quiz.timeLimitSec;
      });
      _setQuizInProgress(false);
    } else {
      final customPractice = ref.read(activeCustomPracticeProvider);
      if (customPractice != null && customPractice.questions.isNotEmpty) {
        setState(() {
          _assignedBundle = null;
          _sessionCategory = customPractice.title;
          _questions = customPractice.questions;
          _optionOrders = _buildOptionOrders(customPractice.questions, attemptSeed);
          _selectedIndexes = List<int?>.filled(customPractice.questions.length, null);
          _currentQuestionIndex = 0;
          _isAnswered = false;
          _awaitingCategoryPick = false;
          _awaitingBriefingStart = false;
          _quizFinished = false;
          _submitting = false;
          _result = null;
          _reviews = const [];
          _xpEarned = 0;
          _isGraded = true;
          _submitError = null;
          _secondsRemaining = QuizSessionService.timeLimitSeconds;
        });
        _setQuizInProgress(true);
        _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
        return;
      }

      final pendingCategory = ref.read(selectedCategoryProvider);
      final shouldAutoStart = forceStartSolo ||
          overrideCategory != null ||
          pendingCategory != null ||
          ref.read(autoStartSoloQuizProvider);

      if (!shouldAutoStart && widget.showCategoryPicker) {
        setState(() {
          _assignedBundle = null;
          _questions = const [];
          _optionOrders = const [];
          _selectedIndexes = const [];
          _currentQuestionIndex = 0;
          _isAnswered = false;
          _awaitingCategoryPick = true;
          _awaitingBriefingStart = false;
          _quizFinished = false;
          _submitting = false;
          _result = null;
          _reviews = const [];
          _xpEarned = 0;
          _isGraded = true;
          _submitError = null;
          _secondsRemaining = QuizSessionService.timeLimitSeconds;
        });
        _setQuizInProgress(false);
        return;
      }

      final bank = ref.read(questionRepositoryProvider).getAll();
      final category = overrideCategory ?? pendingCategory;
      if (pendingCategory != null || ref.read(autoStartSoloQuizProvider)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            ref.read(selectedCategoryProvider.notifier).state = null;
            ref.read(autoStartSoloQuizProvider.notifier).state = false;
          }
        });
      }
      final session = QuizSessionService().buildSession(bank, category: category);
      setState(() {
        _assignedBundle = null;
        _sessionCategory = category ?? 'Mixed';
        _questions = session;
        _optionOrders = _buildOptionOrders(session, attemptSeed);
        _selectedIndexes = List<int?>.filled(session.length, null);
        _currentQuestionIndex = 0;
        _isAnswered = false;
        _awaitingCategoryPick = false;
        _awaitingBriefingStart = false;
        _quizFinished = false;
        _submitting = false;
        _result = null;
        _reviews = const [];
        _xpEarned = 0;
        _isGraded = true;
        _submitError = null;
        _secondsRemaining = QuizSessionService.timeLimitSeconds;
      });
      _setQuizInProgress(session.isNotEmpty);
      if (session.isNotEmpty) {
        _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
      }
    }
  }

  void _openCategoryPicker() {
    _timer?.cancel();
    BrowserLeaveGuard.setEnabled(false);
    ref.read(quizInProgressProvider.notifier).state = false;
    ref.read(activeStudentQuizProvider.notifier).state = null;
    ref.read(activeCustomPracticeProvider.notifier).state = null;
    ref.read(selectedCategoryProvider.notifier).state = null;
    ref.read(autoStartSoloQuizProvider.notifier).state = false;
    _startNewSession();
  }

  Future<void> _joinByCodeFromPicker() async {
    final code = _pickerJoinCodeController.text.trim().toUpperCase();
    if (code.isEmpty) {
      setState(() => _pickerJoinError = 'Enter a join code (e.g. EDU101).');
      return;
    }

    setState(() {
      _pickerJoining = true;
      _pickerJoinError = null;
    });

    try {
      final bundle = await ref.read(quizRepositoryProvider).joinQuizByCode(code);
      if (!mounted) return;
      if (bundle == null) {
        setState(() => _pickerJoinError = 'No published quiz found for code "$code".');
        return;
      }
      if (bundle.questions.isEmpty) {
        setState(() => _pickerJoinError = 'This quiz has no questions yet.');
        return;
      }
      ref.read(activeCustomPracticeProvider.notifier).state = null;
      ref.read(activeStudentQuizProvider.notifier).state = bundle;
      _pickerJoinCodeController.clear();
      _startNewSession();
    } catch (e) {
      if (mounted) {
        setState(() => _pickerJoinError = 'Failed to join quiz: $e');
      }
    } finally {
      if (mounted) setState(() => _pickerJoining = false);
    }
  }

  void _beginAssignedQuiz() {
    _timer?.cancel();
    setState(() => _awaitingBriefingStart = false);
    _setQuizInProgress(true);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _tick() {
    if (!mounted || _quizFinished || _awaitingBriefingStart) return;
    if (_secondsRemaining <= 1) {
      _timer?.cancel();
      setState(() => _secondsRemaining = 0);
      final dialogCtx = _blankWarningDialogContext;
      _blankWarningDialogContext = null;
      if (dialogCtx != null && dialogCtx.mounted) {
        Navigator.of(dialogCtx).pop();
      }
      _finishQuiz();
    } else {
      setState(() => _secondsRemaining -= 1);
    }
  }

  void _handleOptionTap(int index) {
    if (_questions.isEmpty || _awaitingBriefingStart) return;
    if (!_isAssignedQuiz && _isAnswered) return;

    HapticFeedback.lightImpact();
    if (_isAssignedQuiz) {
      ref.read(sfxServiceProvider).play(PixelSfx.tap);
    } else {
      final isRight = _questions[_currentQuestionIndex].isCorrect(index);
      ref.read(sfxServiceProvider).play(isRight ? PixelSfx.correct : PixelSfx.wrong);
    }

    setState(() {
      _selectedIndexes[_currentQuestionIndex] = index;
      _isAnswered = true;
    });
  }

  void _previousQuestion() {
    if (_currentQuestionIndex <= 0) return;
    setState(() {
      _currentQuestionIndex--;
      _isAnswered = _selectedIndexes[_currentQuestionIndex] != null;
    });
  }

  void _advanceQuiz() {
    if (_currentQuestionIndex < _questions.length - 1) {
      setState(() {
        _currentQuestionIndex++;
        _isAnswered = _selectedIndexes[_currentQuestionIndex] != null;
      });
    } else if (_isAssignedQuiz) {
      final firstBlank = _selectedIndexes.indexWhere((s) => s == null);
      if (firstBlank != -1) {
        _confirmSubmitWithBlanks(firstBlank);
      } else {
        _finishQuiz();
      }
    } else {
      _finishQuiz();
    }
  }

  Future<void> _confirmSubmitWithBlanks(int firstBlankIndex) async {
    if (_blankWarningDialogContext != null || _quizFinished || _submitting) return;
    final blankCount = _selectedIndexes.where((s) => s == null).length;
    final countText = blankCount == 1
        ? '1 question is unanswered.'
        : '$blankCount questions are unanswered.';

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) {
        _blankWarningDialogContext = ctx;
        return AlertDialog(
          title: Text(
            'Submit with Blank Answers?',
            style: PixelTheme.displayStyle(16, color: ctx.pixel.ink, weight: FontWeight.w700),
          ),
          content: Text(
            '$countText Only your first attempt is graded.',
            style: PixelTheme.bodyStyle(14, color: ctx.pixel.ink, height: 1.45),
          ),
          actions: [
            PixelButton(
              key: const Key('blank_goto_button'),
              label: 'Go to question ${firstBlankIndex + 1}',
              compact: true,
              variant: PixelButtonVariant.outline,
              onPressed: () => Navigator.pop(ctx, 'goto'),
            ),
            PixelButton(
              key: const Key('blank_submit_anyway_button'),
              label: 'Submit anyway',
              compact: true,
              variant: PixelButtonVariant.gold,
              onPressed: () => Navigator.pop(ctx, 'submit'),
            ),
          ],
        );
      },
    );
    _blankWarningDialogContext = null;

    if (!mounted || _quizFinished || _submitting) return;
    if (action == 'goto') {
      setState(() {
        _currentQuestionIndex = firstBlankIndex;
        _isAnswered = _selectedIndexes[firstBlankIndex] != null;
      });
    } else if (action == 'submit') {
      _finishQuiz();
    }
  }

  Future<void> _confirmExitQuiz() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Leave Quiz?',
          style: PixelTheme.displayStyle(16, color: ctx.pixel.ink, weight: FontWeight.w700),
        ),
        content: Text(
          'Your current quiz progress will not be saved.',
          style: PixelTheme.bodyStyle(14, color: ctx.pixel.ink, height: 1.45),
        ),
        actions: [
          PixelButton(
            label: 'Stay',
            compact: true,
            variant: PixelButtonVariant.outline,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          PixelButton(
            label: 'Leave Quiz',
            compact: true,
            variant: PixelButtonVariant.danger,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (leave == true && mounted) {
      _timer?.cancel();
      BrowserLeaveGuard.setEnabled(false);
      ref.read(quizInProgressProvider.notifier).state = false;
      ref.read(activeStudentQuizProvider.notifier).state = null;
      ref.read(activeCustomPracticeProvider.notifier).state = null;
      widget.onExitToHome?.call();
    }
  }

  void _goHomeFromResultsOrBriefing() {
    _timer?.cancel();
    BrowserLeaveGuard.setEnabled(false);
    ref.read(quizInProgressProvider.notifier).state = false;
    ref.read(activeStudentQuizProvider.notifier).state = null;
    ref.read(activeCustomPracticeProvider.notifier).state = null;
    widget.onExitToHome?.call();
  }

  Future<void> _finishQuiz() async {
    if (_quizFinished || _submitting) return;
    _timer?.cancel();
    _setQuizInProgress(false);
    final now = DateTime.now();

    if (_isAssignedQuiz && _assignedBundle != null) {
      setState(() {
        _submitting = true;
        _submitError = null;
      });
      final authUser = ref.read(authProvider).user;
      final profile = ref.read(profileProvider);
      final QuizSubmissionResult submission;
      try {
        submission = await ref.read(quizRepositoryProvider).submitQuizAttempt(
              quizId: _assignedBundle!.quiz.id,
              studentId: authUser?.id ?? 'guest-student',
              studentName: authUser?.displayName ?? profile.name,
              selectedIndexes: _selectedIndexes,
              submissionId: _submissionId,
            );
      } catch (e) {
        if (!mounted) return;
        // Submission failed — answers are still unsubmitted, so re-arm leave guard.
        _setQuizInProgress(true);
        setState(() {
          _submitting = false;
          _submitError = e is PostgrestException
              ? e.message
              : e.toString().replaceFirst('Exception: ', '');
        });
        return;
      }

      final result = ScoreResult(
        correct: submission.correct,
        incorrect: submission.incorrect,
        skipped: submission.skipped,
        total: submission.total,
        percent: submission.percent,
        feedback: submission.feedback,
      );

      ref.read(attemptsProvider.notifier).addAttempt(QuizAttempt(
            id: submission.attemptId,
            date: now,
            category: _assignedBundle!.quiz.title,
            correct: submission.correct,
            incorrect: submission.incorrect,
            skipped: submission.skipped,
            total: submission.total,
            xpEarned: submission.xpEarned,
          ));

      ref.read(profileProvider.notifier).applyQuizResult(
            xpEarned: submission.xpEarned,
            // A practice retake must not replace the best graded score.
            percent: submission.isGraded ? submission.percent : 0,
            activityTime: now,
          );
      final updatedProfile = ref.read(profileProvider);
      await ref.read(authProvider.notifier).syncStats(
            xp: updatedProfile.xp,
            streak: updatedProfile.streak,
            lastActiveDate: updatedProfile.lastActiveDate,
            highScorePercent: updatedProfile.highScorePercent,
          );

      ref.invalidate(quizAttemptsProvider(_assignedBundle!.quiz.id));
      ref.invalidate(globalLeaderboardProvider);
      HapticFeedback.mediumImpact();
      ref.read(sfxServiceProvider).play(PixelSfx.victory);

      if (!mounted) return;
      setState(() {
        _result = result;
        _reviews = submission.reviews;
        _xpEarned = submission.xpEarned;
        _isGraded = submission.isGraded;
        _submitting = false;
        _quizFinished = true;
      });
      return;
    }

    final result = ScoringService.calculate(
      questions: _questions,
      selectedIndexes: _selectedIndexes,
    );
    final xp = result.correct * 20;

    ref.read(attemptsProvider.notifier).addAttempt(QuizAttempt(
          id: now.microsecondsSinceEpoch.toString(),
          date: now,
          category: _sessionCategory,
          correct: result.correct,
          incorrect: result.incorrect,
          skipped: result.skipped,
          total: result.total,
          xpEarned: xp,
        ));

    ref.read(profileProvider.notifier).applyQuizResult(
          xpEarned: xp,
          percent: result.percent,
          activityTime: now,
        );
    final updatedProfile = ref.read(profileProvider);
    ref.read(authProvider.notifier).syncStats(
          xp: updatedProfile.xp,
          streak: updatedProfile.streak,
          lastActiveDate: updatedProfile.lastActiveDate,
          highScorePercent: updatedProfile.highScorePercent,
        );

    HapticFeedback.mediumImpact();
    ref.read(sfxServiceProvider).play(PixelSfx.victory);

    setState(() {
      _result = result;
      _xpEarned = xp;
      _quizFinished = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final submitError = _submitError;
    if (submitError != null) return _buildSubmitErrorView(submitError);
    if (_submitting) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('Grading your quiz...'),
          ],
        ),
      );
    }
    if (_quizFinished && _result != null) {
      return _buildResultsView(_result!);
    }
    if (_awaitingCategoryPick) {
      return _buildCategoryPickerView();
    }
    if (_questions.isEmpty) {
      return PixelStateBanner(
        icon: const PixelSpriteIcon(PixelSprite.scroll, size: 48),
        title: 'No Questions Available',
        message: 'Return to Home and pick another category or join code.',
        action: widget.onExitToHome == null
            ? null
            : PixelButton(label: 'Back to Home', onPressed: _goHomeFromResultsOrBriefing),
      );
    }
    if (_awaitingBriefingStart && _assignedBundle != null) {
      return _buildBriefingView(_assignedBundle!);
    }
    return _buildQuestionView();
  }

  Widget _buildCategoryPickerView() {
    final tokens = context.pixel;
    final questionRepo = ref.watch(questionRepositoryProvider);
    final categories = questionRepo.getCategories();
    final totalQuestions = questionRepo.getAll().length;

    return PixelResponsiveContainer(
      key: const Key('quiz_category_picker'),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 780;
          final cols = pixelGridColumns(constraints.maxWidth);
          const gutter = 16.0;
          final tileWidth = (constraints.maxWidth - gutter * (cols - 1)) / cols;

          final mixedCard = PixelPanel(
            color: tokens.surface,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: tokens.surfaceAlt,
                        border: Border.all(color: tokens.border, width: 2),
                      ),
                      child: const PixelSpriteIcon(PixelSprite.pencilSword, size: 32),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Choose Your Quiz',
                            style: PixelTheme.displayStyle(18, color: tokens.primary),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Pick a topic below or launch a mixed 10-question timed run.',
                            style: PixelTheme.bodyStyle(13, color: tokens.mutedInk),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    PixelButton(
                      key: const Key('quiz_picker_mixed_button'),
                      label: 'Mixed · All Topics',
                      icon: const PixelSpriteIcon(PixelSprite.pencilSword, size: 18),
                      expand: !isWide,
                      onPressed: totalQuestions == 0
                          ? null
                          : () => _startNewSession(forceStartSolo: true),
                    ),
                    PixelBadge(
                      compact: true,
                      color: tokens.surfaceAlt,
                      textColor: tokens.ink,
                      leading: const PixelSpriteIcon(PixelSprite.hourglass, size: 14),
                      label: '10 Qs · 2 min',
                    ),
                  ],
                ),
              ],
            ),
          );

          final joinCodeCard = PixelPanel(
            color: tokens.surfaceAlt,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const PixelSpriteIcon(PixelSprite.key, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Have a Teacher Code?',
                        style: PixelTheme.displayStyle(14, color: tokens.ink),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Enter a 6-character class code to open the quiz briefing.',
                  style: PixelTheme.bodyStyle(12, color: tokens.mutedInk),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: PixelTextField(
                        key: const Key('quiz_picker_join_code_field'),
                        controller: _pickerJoinCodeController,
                        textCapitalization: TextCapitalization.characters,
                        hintText: 'Code (e.g. EDU101)',
                        isDense: true,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                          LengthLimitingTextInputFormatter(6),
                        ],
                        onChanged: (_) {
                          if (_pickerJoinError != null) {
                            setState(() => _pickerJoinError = null);
                          }
                        },
                        onSubmitted: (_) => _joinByCodeFromPicker(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    PixelButton(
                      key: const Key('quiz_picker_join_button'),
                      label: 'Join',
                      variant: PixelButtonVariant.gold,
                      isLoading: _pickerJoining,
                      onPressed: _pickerJoining ? null : _joinByCodeFromPicker,
                    ),
                  ],
                ),
                if (_pickerJoinError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _pickerJoinError!,
                    style: PixelTheme.bodyStyle(
                      12,
                      color: tokens.danger,
                      weight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isWide)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 7, child: mixedCard),
                      const SizedBox(width: 16),
                      Expanded(flex: 5, child: joinCodeCard),
                    ],
                  ),
                )
              else ...[
                mixedCard,
                const SizedBox(height: 12),
                joinCodeCard,
              ],
              const SizedBox(height: 24),
              Text(
                'Practice by Category',
                style: PixelTheme.displayStyle(16, color: tokens.ink),
              ),
              const SizedBox(height: 12),
              if (categories.isEmpty)
                PixelStateBanner(
                  icon: const PixelSpriteIcon(PixelSprite.scroll, size: 40),
                  title: 'No Solo Quests Yet',
                  message: 'No questions loaded in the local practice bank.',
                )
              else
                Wrap(
                  spacing: gutter,
                  runSpacing: gutter,
                  children: [
                    for (final category in categories)
                      SizedBox(
                        width: cols == 1 ? constraints.maxWidth : tileWidth,
                        child: PixelPanel(
                          key: Key('quiz_picker_category_$category'),
                          onTap: () => _startNewSession(
                            forceStartSolo: true,
                            overrideCategory: category,
                          ),
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: tokens.surfaceAlt,
                                  border: Border.all(color: tokens.border, width: 2),
                                ),
                                child: PixelSpriteIcon(_spriteForCategory(category), size: 28),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      category,
                                      style: PixelTheme.displayStyle(13, color: tokens.ink),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      questionCountLabel(
                                        questionRepo.getByCategory(category).length,
                                      ),
                                      style: PixelTheme.bodyStyle(12, color: tokens.mutedInk),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(Icons.chevron_right, color: tokens.ink),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }

  PixelSprite _spriteForCategory(String category) {
    switch (category) {
      case 'Technology':
        return PixelSprite.device;
      case 'Computing Basics':
        return PixelSprite.chip;
      case 'Science':
        return PixelSprite.flask;
      case 'Mathematics':
        return PixelSprite.abacus;
      case 'General Knowledge':
        return PixelSprite.globe;
      default:
        return PixelSprite.scroll;
    }
  }

  Widget _buildBriefingView(StudentQuizBundle bundle) {
    final tokens = context.pixel;
    return PixelResponsiveContainer(
      maxWidth: 640,
      child: PixelPanel(
        color: tokens.surface,
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const PixelSpriteIcon(PixelSprite.scroll, size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        bundle.quiz.title,
                        style: PixelTheme.displayStyle(18, color: tokens.primary),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'By ${bundle.quiz.teacherName}',
                        style: PixelTheme.bodyStyle(13, color: tokens.mutedInk),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (bundle.quiz.description.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                bundle.quiz.description,
                style: PixelTheme.bodyStyle(14, color: tokens.ink, height: 1.4),
              ),
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                PixelBadge(
                  compact: true,
                  color: tokens.surfaceAlt,
                  textColor: tokens.ink,
                  label: bundle.quiz.category,
                ),
                PixelBadge(
                  compact: true,
                  color: tokens.gold,
                  textColor: tokens.onGold,
                  label: questionCountLabel(bundle.questions.length),
                ),
                PixelBadge(
                  compact: true,
                  color: tokens.surfaceAlt,
                  textColor: tokens.ink,
                  leading: const PixelSpriteIcon(PixelSprite.hourglass, size: 14),
                  label: formatMinutes(bundle.quiz.timeLimitSec),
                ),
              ],
            ),
            const SizedBox(height: 16),
            PixelPanel(
              color: tokens.surfaceAlt,
              shadowOffset: Offset.zero,
              padding: const EdgeInsets.all(12),
              child: Text(
                'The timer starts when you click Begin Quiz. You can navigate back and change answers before clicking Finish Quiz. Only your first attempt is graded; after that you can retake the quiz for practice.',
                style: PixelTheme.bodyStyle(13, color: tokens.ink, height: 1.4),
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                PixelButton(
                  label: 'Begin Quiz',
                  icon: const PixelSpriteIcon(PixelSprite.scroll, size: 18),
                  onPressed: _beginAssignedQuiz,
                ),
                if (bundle.studyGuide != null)
                  PixelButton(
                    key: const Key('briefing_read_tome_button'),
                    label: 'Read Study Tome',
                    variant: PixelButtonVariant.gold,
                    icon: const PixelSpriteIcon(PixelSprite.tome, size: 18),
                    onPressed: () {
                      final router = GoRouter.maybeOf(context);
                      if (router != null) {
                        router.push(
                          '/study-tome',
                          extra: StudyTomeRouteArgs(guide: bundle.studyGuide!),
                        );
                        return;
                      }
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => StudyGuideViewerView(guide: bundle.studyGuide!),
                        ),
                      );
                    },
                  ),
                if (widget.onExitToHome != null)
                  PixelButton(
                    label: 'Back to Home',
                    variant: PixelButtonVariant.outline,
                    onPressed: _goHomeFromResultsOrBriefing,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSubmitErrorView(String message) {
    return PixelResponsiveContainer(
      maxWidth: 560,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          PixelStateBanner(
            icon: const PixelSpriteIcon(PixelSprite.cross, size: 40),
            title: 'Quiz Not Submitted',
            message: '$message Your answers are still here.',
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              PixelButton(label: 'Send Again', onPressed: _finishQuiz),
              if (widget.onExitToHome != null)
                PixelButton(
                  label: 'Back to Home',
                  variant: PixelButtonVariant.outline,
                  onPressed: _goHomeFromResultsOrBriefing,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildResultsView(ScoreResult result) {
    final tokens = context.pixel;
    return PixelResponsiveContainer(
      maxWidth: 720,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PixelPanel(
            color: tokens.surface,
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                // The trophy is for a good score, not for every finished quiz.
                PixelSpriteIcon(
                  result.percent >= 70 ? PixelSprite.trophy : PixelSprite.scroll,
                  size: 64,
                ),
                const SizedBox(height: 12),
                Text(
                  _assignedBundle?.quiz.title ?? 'Solo Practice · $_sessionCategory',
                  textAlign: TextAlign.center,
                  style: PixelTheme.bodyStyle(14, color: tokens.mutedInk, weight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  result.feedback,
                  textAlign: TextAlign.center,
                  style: PixelTheme.displayStyle(22, color: tokens.primary),
                ),
                const SizedBox(height: 8),
                Text(
                  'You scored ${result.correct} / ${result.total} correct '
                  '(${result.percent.toStringAsFixed(0)}%)',
                  textAlign: TextAlign.center,
                  style: PixelTheme.bodyStyle(16, color: tokens.ink, weight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  '${result.incorrect} incorrect · ${result.skipped} skipped',
                  textAlign: TextAlign.center,
                  style: PixelTheme.bodyStyle(13, color: tokens.mutedInk),
                ),
                if (_xpEarned > 0) ...[
                  const SizedBox(height: 14),
                  PixelBadge(
                    color: tokens.gold,
                    textColor: tokens.onGold,
                    leading: const PixelSpriteIcon(PixelSprite.coin, size: 18),
                    label: '+$_xpEarned XP Earned',
                  ),
                ],
                if (!_isGraded) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Practice run. Your first attempt is the one that counts.',
                    textAlign: TextAlign.center,
                    style: PixelTheme.bodyStyle(13, color: tokens.mutedInk),
                  ),
                ],
                const SizedBox(height: 20),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    PixelButton(
                      label: _assignedBundle == null ? 'Try Again' : 'Practice Again',
                      icon: const PixelSpriteIcon(PixelSprite.scroll, size: 18),
                      onPressed: () => _startNewSession(
                        forceStartSolo: true,
                        overrideCategory:
                            _assignedBundle == null && _sessionCategory != 'Mixed'
                                ? _sessionCategory
                                : null,
                      ),
                    ),
                    if (_assignedBundle == null && widget.showCategoryPicker)
                      PixelButton(
                        key: const Key('results_choose_category_button'),
                        label: 'Choose Category',
                        variant: PixelButtonVariant.secondary,
                        onPressed: _openCategoryPicker,
                      ),
                    if (widget.onExitToHome != null)
                      PixelButton(
                        label: 'Back to Home',
                        variant: PixelButtonVariant.outline,
                        onPressed: _goHomeFromResultsOrBriefing,
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (_reviews.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text('Answer Review', style: PixelTheme.displayStyle(16, color: tokens.ink)),
            const SizedBox(height: 10),
            for (var i = 0; i < _questions.length && i < _reviews.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _buildReviewCard(i, _questions[i], _reviews[i], _selectedIndexes[i]),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildReviewCard(
    int index,
    Question q,
    QuestionReview review,
    int? selected,
  ) {
    final tokens = context.pixel;
    final isCorrect = selected == review.correctIndex;
    final correctText = review.correctIndex >= 0 && review.correctIndex < q.options.length
        ? q.options[review.correctIndex]
        : '';

    return PixelPanel(
      borderColor: isCorrect ? tokens.success : tokens.danger,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              PixelSpriteIcon(isCorrect ? PixelSprite.check : PixelSprite.cross, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Q${index + 1}: ${q.text}',
                  style: PixelTheme.bodyStyle(15, color: tokens.ink, weight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              if (selected != null && _displayLetterFor(index, selected) != null) ...[
                _ReviewLetterTag(
                  letter: _displayLetterFor(index, selected)!,
                  color: isCorrect ? tokens.success : tokens.danger,
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  'Your answer: ${selected == null ? 'Skipped' : q.options[selected]}',
                  style: PixelTheme.bodyStyle(
                    13,
                    color: isCorrect ? tokens.success : tokens.danger,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (!isCorrect) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                if (_displayLetterFor(index, review.correctIndex) != null) ...[
                  _ReviewLetterTag(
                    letter: _displayLetterFor(index, review.correctIndex)!,
                    color: tokens.success,
                  ),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    'Correct answer: $correctText',
                    style: PixelTheme.bodyStyle(13, color: tokens.success, weight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
          if (review.explanation.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(review.explanation, style: PixelTheme.bodyStyle(13, color: tokens.mutedInk)),
          ],
        ],
      ),
    );
  }

  Widget _buildQuestionView() {
    final tokens = context.pixel;
    final currentQuestion = _questions[_currentQuestionIndex];
    final order = _orderForQuestion(_currentQuestionIndex);
    final selected = _selectedIndexes[_currentQuestionIndex];
    final optionsEnabled = _isAssignedQuiz || !_isAnswered;
    final lowOnTime = _secondsRemaining <= 20;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final headerText = _assignedBundle != null
        ? '${_assignedBundle!.quiz.title} · by ${_assignedBundle!.quiz.teacherName}'
        : 'Solo Practice · $_sessionCategory';

    return OptionKeyboardShortcuts(
      enabled: optionsEnabled && !_awaitingBriefingStart && !_quizFinished && !_submitting,
      optionCount: order.length,
      onSelectDisplayIndex: (displayIdx) {
        if (displayIdx >= 0 && displayIdx < order.length) {
          _handleOptionTap(order[displayIdx]);
        }
      },
      child: Center(
        child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      headerText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PixelTheme.displayStyle(11, color: tokens.primary),
                    ),
                  ),
                  if (widget.onExitToHome != null) ...[
                    const SizedBox(width: 8),
                    PixelButton(
                      label: 'Exit',
                      compact: true,
                      variant: PixelButtonVariant.outline,
                      onPressed: _confirmExitQuiz,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Question ${_currentQuestionIndex + 1} of ${_questions.length}',
                    style: PixelTheme.displayStyle(13, color: tokens.ink),
                  ),
                  AnimatedOpacity(
                    duration: disableAnimations
                        ? Duration.zero
                        : const Duration(milliseconds: 250),
                    opacity: (lowOnTime && !disableAnimations && _secondsRemaining.isOdd)
                        ? 0.65
                        : 1.0,
                    child: Container(
                      key: const Key('quiz_timer'),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: lowOnTime
                            ? tokens.danger.withValues(alpha: 0.14)
                            : tokens.surfaceAlt,
                        border: Border.all(
                          color: lowOnTime ? tokens.danger : tokens.border,
                          width: 2,
                        ),
                      ),
                      child: Row(
                        children: [
                          const PixelSpriteIcon(PixelSprite.hourglass, size: 16),
                          const SizedBox(width: 6),
                          Text(
                            formatMinutes(_secondsRemaining),
                            style: PixelTheme.displayStyle(
                              13,
                              color: lowOnTime ? tokens.danger : tokens.ink,
                              weight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              PixelProgressBar(
                value: (_currentQuestionIndex + 1) / _questions.length,
                fillColor: lowOnTime ? tokens.danger : tokens.primary,
                segments: _questions.length.clamp(1, 20),
              ),
              const SizedBox(height: 14),
              PixelPanel(
                color: tokens.surface,
                padding: const EdgeInsets.all(18),
                child: Text(
                  currentQuestion.text,
                  style: PixelTheme.bodyStyle(
                    17,
                    color: tokens.ink,
                    weight: FontWeight.w700,
                    height: 1.45,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _isAssignedQuiz
                    ? 'Tap an option to select (you can change answers before Finish Quiz).'
                    : 'Answers lock on tap with instant explanation.',
                style: PixelTheme.bodyStyle(12, color: tokens.mutedInk),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: ListView.builder(
                  itemCount: order.length,
                  itemBuilder: (context, displayIdx) {
                    final origIdx = order[displayIdx];
                    final optionText = currentQuestion.options[origIdx];
                    final letter = String.fromCharCode(65 + displayIdx);
                    var borderColor = tokens.border;
                    var bgColor = tokens.surface;
                    Widget? trailing;

                    if (_isAssignedQuiz) {
                      if (selected == origIdx) {
                        borderColor = tokens.primary;
                        bgColor = tokens.primary.withValues(alpha: 0.14);
                      }
                    } else if (_isAnswered) {
                      if (origIdx == currentQuestion.correctIndex) {
                        borderColor = tokens.success;
                        bgColor = tokens.success.withValues(alpha: 0.16);
                        trailing = const PixelSpriteIcon(PixelSprite.check, size: 18);
                      } else if (selected == origIdx) {
                        borderColor = tokens.danger;
                        bgColor = tokens.danger.withValues(alpha: 0.16);
                        trailing = const PixelSpriteIcon(PixelSprite.cross, size: 18);
                      }
                    }

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: PixelOptionTile(
                        key: Key('quiz_option_$displayIdx'),
                        letter: letter,
                        text: optionText,
                        selected: selected == origIdx,
                        enabled: optionsEnabled,
                        backgroundColor: bgColor,
                        borderColor: borderColor,
                        trailing: trailing,
                        onTap: optionsEnabled ? () => _handleOptionTap(origIdx) : null,
                      ),
                    );
                  },
                ),
              ),
              if (!_isAssignedQuiz && _isAnswered && currentQuestion.explanation.isNotEmpty) ...[
                PixelPanel(
                  color: tokens.surfaceAlt,
                  shadowOffset: const Offset(2, 2),
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Explanation:',
                        style: PixelTheme.displayStyle(11, color: tokens.primary),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        currentQuestion.explanation,
                        style: PixelTheme.bodyStyle(13, color: tokens.ink, height: 1.35),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (_isAssignedQuiz || _isAnswered)
                Row(
                  children: [
                    if (_isAssignedQuiz && _currentQuestionIndex > 0) ...[
                      Expanded(
                        child: PixelButton(
                          label: 'Previous',
                          variant: PixelButtonVariant.outline,
                          onPressed: _previousQuestion,
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      flex: 2,
                      child: PixelButton(
                        label: _currentQuestionIndex == _questions.length - 1
                            ? 'Finish Quiz'
                            : 'Next Question',
                        expand: true,
                        onPressed: _advanceQuiz,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    ),
    );
  }
}

class _ReviewLetterTag extends StatelessWidget {
  const _ReviewLetterTag({required this.letter, required this.color});

  final String letter;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        border: Border.all(color: color, width: 1.5),
      ),
      child: Text(
        letter,
        style: PixelTheme.displayStyle(10, color: color, weight: FontWeight.w700),
      ),
    );
  }
}
