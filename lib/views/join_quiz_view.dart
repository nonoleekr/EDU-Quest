import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/app_user.dart';
import '../providers/auth_provider.dart';
import '../providers/quiz_providers.dart';
import '../providers/repository_providers.dart';
import '../services/pending_join_storage.dart';
import '../theme/pixel_theme.dart';
import '../utils/invite_link.dart';
import '../widgets/navigation_shell.dart';
import '../widgets/pixel/pixel_badge.dart';
import '../widgets/pixel/pixel_button.dart';
import '../widgets/pixel/pixel_panel.dart';
import '../widgets/pixel/pixel_responsive.dart';
import '../widgets/pixel/pixel_sprites.dart';
import '../widgets/pixel/pixel_text_field.dart';

/// Direct invite landing page for `/join/:code`.
///
/// Looks up the published teacher quiz by join code and hands the student
/// directly into the Pre-Quiz Briefing on `/student`.
class JoinQuizView extends ConsumerStatefulWidget {
  const JoinQuizView({super.key, required this.code});

  final String code;

  @override
  ConsumerState<JoinQuizView> createState() => _JoinQuizViewState();
}

class _JoinQuizViewState extends ConsumerState<JoinQuizView> {
  late final TextEditingController _codeController;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initialCode = normalizeJoinCode(widget.code);
    _codeController = TextEditingController(text: initialCode);
    PendingJoinStorage.write(null);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final user = ref.read(authProvider).user;
      if (user != null && !user.isTeacher && initialCode.isNotEmpty) {
        _lookupAndOpen(initialCode);
      } else if (initialCode.isEmpty) {
        setState(() => _error = 'Enter a 6-character quiz code to join.');
      }
    });
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _lookupAndOpen(String rawCode) async {
    final code = normalizeJoinCode(rawCode);
    if (code.isEmpty) {
      setState(() => _error = 'Enter a 6-character quiz code to join.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final bundle = await ref.read(quizRepositoryProvider).joinQuizByCode(code);
      if (!mounted) return;
      if (bundle == null) {
        setState(() {
          _loading = false;
          _error = 'No published quiz found for code "$code".';
        });
        return;
      }
      if (bundle.questions.isEmpty) {
        setState(() {
          _loading = false;
          _error = 'Quiz "$code" has no questions yet.';
        });
        return;
      }

      PendingJoinStorage.write(null);
      ref.read(activeCustomPracticeProvider.notifier).state = null;
      ref.read(activeStudentQuizProvider.notifier).state = bundle;
      context.go('/student?tab=quiz');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load quiz "$code": ${e.toString().replaceFirst('Exception: ', '')}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final user = auth.user;
    final tokens = context.pixel;
    final normalizedCode = normalizeJoinCode(widget.code);

    return Scaffold(
      key: const Key('join_quiz_view'),
      appBar: AppBar(
        title: Row(
          children: [
            const PixelSpriteIcon(PixelSprite.key, size: 22),
            const SizedBox(width: 10),
            Text('Join Quiz', style: PixelTheme.displayStyle(18, color: tokens.onPrimary)),
          ],
        ),
        actions: const [PixelHudActions(), SizedBox(width: 4)],
      ),
      body: PixelResponsiveContainer(
        maxWidth: 540,
        child: _buildBody(context, user, normalizedCode, tokens),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppUser? user,
    String code,
    PixelThemeTokens tokens,
  ) {
    if (user != null && user.isTeacher) {
      return PixelPanel(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(child: PixelSpriteIcon(PixelSprite.teacherAvatarHead, size: 48)),
            const SizedBox(height: 14),
            Text(
              'Teacher Account Active',
              textAlign: TextAlign.center,
              style: PixelTheme.displayStyle(16, color: tokens.ink),
            ),
            const SizedBox(height: 8),
            Text(
              'You are signed in as a Teacher (${user.displayName}). Sign out and use a Student account to join quiz ${code.isEmpty ? 'by code' : code} as a player.',
              textAlign: TextAlign.center,
              style: PixelTheme.bodyStyle(14, color: tokens.mutedInk, height: 1.45),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                PixelButton(
                  label: 'Back to My Quizzes',
                  onPressed: () => context.go('/teacher'),
                ),
                PixelButton(
                  label: 'Switch to Student',
                  variant: PixelButtonVariant.outline,
                  onPressed: () async {
                    if (code.isNotEmpty) {
                      PendingJoinStorage.write(code);
                    }
                    await ref.read(authProvider.notifier).signOut();
                    if (context.mounted) {
                      context.go(code.isEmpty ? '/auth' : '/auth?join=$code');
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (_loading) {
      return PixelPanel(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const PixelSpriteIcon(PixelSprite.key, size: 42),
            const SizedBox(height: 16),
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(
              'Opening Quest $code...',
              textAlign: TextAlign.center,
              style: PixelTheme.displayStyle(15, color: tokens.ink),
            ),
          ],
        ),
      );
    }

    return PixelPanel(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const PixelSpriteIcon(PixelSprite.key, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Join a Teacher Quiz',
                  style: PixelTheme.displayStyle(16, color: tokens.ink),
                ),
              ),
              if (code.isNotEmpty)
                PixelBadge(
                  compact: true,
                  color: tokens.gold,
                  textColor: tokens.onGold,
                  label: code,
                ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: tokens.danger.withValues(alpha: 0.12),
                border: Border.all(color: tokens.danger, width: 2),
              ),
              child: Text(
                _error!,
                style: PixelTheme.bodyStyle(13, color: tokens.danger, weight: FontWeight.w600),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: PixelTextField(
                  key: const Key('join_route_code_field'),
                  controller: _codeController,
                  textCapitalization: TextCapitalization.characters,
                  hintText: 'Code (e.g. EDU101)',
                  isDense: true,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                    LengthLimitingTextInputFormatter(6),
                  ],
                  onSubmitted: _lookupAndOpen,
                ),
              ),
              const SizedBox(width: 10),
              PixelButton(
                key: const Key('join_route_submit_button'),
                label: 'Join',
                variant: PixelButtonVariant.gold,
                onPressed: () => _lookupAndOpen(_codeController.text),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: PixelButton(
              label: 'Back to Home',
              compact: true,
              variant: PixelButtonVariant.outline,
              onPressed: () => context.go(user == null ? '/auth' : '/student'),
            ),
          ),
        ],
      ),
    );
  }
}
