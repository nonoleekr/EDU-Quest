import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth_provider.dart';
import '../providers/preferences_provider.dart';
import '../providers/quiz_providers.dart';
import '../services/browser_leave_guard.dart';
import '../theme/pixel_theme.dart';
import '../widgets/pixel/pixel_button.dart';
import '../widgets/pixel/pixel_panel.dart';
import '../widgets/pixel/pixel_responsive.dart';
import '../widgets/pixel/pixel_sprites.dart';
import 'router.dart';

/// Root widget of the EduQuest application using role-based `go_router` and
/// the 16-bit Pixel RPG Daylight Scroll (light) / Dungeon Night (dark) themes.
class EduQuestApp extends ConsumerWidget {
  const EduQuestApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final authGate = ref.watch(
      authProvider.select((s) => (s.isRestoringSession, s.sessionRestoreError)),
    );

    ref.listen<bool>(quizInProgressProvider, (_, active) {
      BrowserLeaveGuard.setEnabled(active);
    });

    return MaterialApp.router(
      title: 'EduQuest',
      debugShowCheckedModeBanner: false,
      theme: PixelTheme.light(),
      darkTheme: PixelTheme.dark(),
      themeMode: themeMode,
      routerConfig: router,
      builder: (context, child) {
        final isRestoring = authGate.$1;
        final restoreError = authGate.$2;

        if (isRestoring) {
          return const _SessionRestoringScreen();
        }
        if (restoreError != null) {
          return _SessionRestoreErrorScreen(
            errorMessage: restoreError,
            onRetry: () => ref.read(authProvider.notifier).restoreSession(),
            onSignOut: () => ref.read(authProvider.notifier).signOut(),
          );
        }
        return child ?? const SizedBox.shrink();
      },
    );
  }
}

class _SessionRestoringScreen extends StatelessWidget {
  const _SessionRestoringScreen();

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    return Scaffold(
      key: const Key('session_restoring_screen'),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: PixelPanel(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const PixelSpriteIcon(PixelSprite.shield, size: 42),
                  const SizedBox(height: 16),
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(
                    'Restoring your session...',
                    textAlign: TextAlign.center,
                    style: PixelTheme.displayStyle(14, color: tokens.ink),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SessionRestoreErrorScreen extends StatelessWidget {
  const _SessionRestoreErrorScreen({
    required this.errorMessage,
    required this.onRetry,
    required this.onSignOut,
  });

  final String errorMessage;
  final VoidCallback onRetry;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const Key('session_restore_error_screen'),
      body: PixelStateBanner(
        icon: const PixelSpriteIcon(PixelSprite.shield, size: 46),
        title: 'Could Not Load Your Profile',
        message:
            'You are still signed in, but EduQuest could not reach the server to load your profile ($errorMessage). Check your connection and try again.',
        action: Wrap(
          spacing: 12,
          runSpacing: 10,
          alignment: WrapAlignment.center,
          children: [
            PixelButton(
              key: const Key('session_restore_retry_button'),
              label: 'Retry',
              variant: PixelButtonVariant.gold,
              onPressed: onRetry,
            ),
            PixelButton(
              key: const Key('session_restore_signout_button'),
              label: 'Sign Out',
              variant: PixelButtonVariant.outline,
              onPressed: onSignOut,
            ),
          ],
        ),
      ),
    );
  }
}
