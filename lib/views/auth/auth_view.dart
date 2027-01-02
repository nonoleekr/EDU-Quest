import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/local/user_scope.dart';
import '../../models/app_user.dart';
import '../../providers/attempts_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/daily_quest_providers.dart';
import '../../providers/profile_provider.dart';
import '../../providers/repository_providers.dart';
import '../../services/external_url.dart';
import '../../services/pending_join_storage.dart';
import '../../theme/pixel_theme.dart';
import '../../widgets/navigation_shell.dart';
import '../../widgets/pixel/pixel_atmosphere.dart';
import '../../widgets/pixel/pixel_badge.dart';
import '../../widgets/pixel/pixel_button.dart';
import '../../widgets/pixel/pixel_panel.dart';
import '../../widgets/pixel/pixel_sprites.dart';
import '../../widgets/pixel/pixel_text_field.dart';

class AuthView extends ConsumerStatefulWidget {
  const AuthView({super.key, this.pendingJoinCode});

  final String? pendingJoinCode;

  @override
  ConsumerState<AuthView> createState() => _AuthViewState();
}

class _AuthViewState extends ConsumerState<AuthView> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();
  bool _isSignUp = false;
  UserRole _selectedRole = UserRole.student;
  bool _dismissedPendingJoin = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final notifier = ref.read(authProvider.notifier);
    if (_isSignUp) {
      await notifier.signUp(
        email: _emailController.text,
        password: _passwordController.text,
        displayName: _nameController.text,
        role: _selectedRole,
      );
    } else {
      await notifier.signIn(
        email: _emailController.text,
        password: _passwordController.text,
      );
    }
  }

  Future<void> _resetDemo() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Reset the demo?', style: PixelTheme.displayStyle(16, color: ctx.pixel.ink)),
        content: Text(
          'This deletes the demo accounts, quizzes and results you made on this device.',
          style: PixelTheme.bodyStyle(14, color: ctx.pixel.ink, height: 1.45),
        ),
        actions: [
          PixelButton(
            label: 'Cancel',
            compact: true,
            variant: PixelButtonVariant.outline,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          PixelButton(
            label: 'Reset',
            compact: true,
            variant: PixelButtonVariant.danger,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    // Collect demo + guest scope IDs before clearing demo auth store so ONLY
    // demo/guest progress is wiped and any cloud user IDs stay untouched.
    final demoScopeIds = <String>{
      UserScope.guestScopeId,
      for (final u in ref.read(authRepositoryProvider).getAllUsersSync()) u.id,
    };
    await ref.read(demoStoreProvider)?.clear();
    await ref.read(profileRepositoryProvider).clearForUsers(demoScopeIds);
    await ref.read(attemptRepositoryProvider).clearForUsers(demoScopeIds);
    await ref.read(dailyQuestRepositoryProvider).clearForUsers(demoScopeIds);
    if (!mounted) return;
    ref.invalidate(authRepositoryProvider);
    ref.invalidate(profileProvider);
    ref.invalidate(attemptsProvider);
    ref.invalidate(todayDailyQuestProvider);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('The demo is back to how it started.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final isCloud = ref.watch(isSupabaseConfiguredProvider);
    final tokens = context.pixel;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const PixelSpriteIcon(PixelSprite.shield, size: 22),
            const SizedBox(width: 10),
            Text('EduQuest', style: PixelTheme.displayStyle(18, color: tokens.onPrimary)),
          ],
        ),
        actions: const [PixelHudActions(), SizedBox(width: 4)],
      ),
      body: PixelCanvasBackdrop(
        child: SafeArea(
          child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 840;
            final formCard = _buildAuthCard(authState, isCloud, tokens);
            final crestPanel = _buildCrestPanel(tokens, isCloud, compact: !isWide);

            return SingleChildScrollView(
              padding: EdgeInsets.all(isWide ? 32 : 16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 960),
                  child: isWide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 5, child: crestPanel),
                            const SizedBox(width: 24),
                            Expanded(flex: 7, child: formCard),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            crestPanel,
                            const SizedBox(height: 12),
                            formCard,
                          ],
                        ),
                ),
              ),
            );
          },
        ),
        ),
      ),
    );
  }

  Widget _buildCrestPanel(PixelThemeTokens tokens, bool isCloud, {required bool compact}) {
    return _CrestCard(isCloud: isCloud, compact: compact);
  }

  Widget _buildAuthCard(AuthState authState, bool isCloud, PixelThemeTokens tokens) {
    final pendingJoin = _dismissedPendingJoin ? null : widget.pendingJoinCode;
    return PixelPanel(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (pendingJoin != null && pendingJoin.isNotEmpty) ...[
            Container(
              key: const Key('auth_pending_join_banner'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: tokens.gold.withValues(alpha: 0.24),
                border: Border.all(color: tokens.border, width: 2),
              ),
              child: Row(
                children: [
                  const PixelSpriteIcon(PixelSprite.key, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Invited to Quiz $pendingJoin — sign in to jump right in.',
                      style: PixelTheme.bodyStyle(
                        13,
                        color: tokens.ink,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Dismiss invite',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.close, size: 16, color: tokens.ink),
                    onPressed: () {
                      PendingJoinStorage.write(null);
                      setState(() => _dismissedPendingJoin = true);
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('Sign In')),
              ButtonSegment(
                value: true,
                label: FittedBox(fit: BoxFit.scaleDown, child: Text('Create Account')),
              ),
            ],
            selected: {_isSignUp},
            onSelectionChanged: (set) {
              ref.read(authProvider.notifier).clearError();
              setState(() => _isSignUp = set.first);
            },
          ),
          const SizedBox(height: 16),
          if (_isSignUp) ...[
            PixelTextField(
              controller: _nameController,
              labelText: 'Full Name',
              prefixIcon: const Icon(Icons.person_outline),
              onChanged: (_) => ref.read(authProvider.notifier).clearError(),
            ),
            const SizedBox(height: 12),
            Text(
              'Choose your role:',
              style: PixelTheme.displayStyle(12, color: tokens.ink),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _RolePickTile(
                    title: 'Student',
                    subtitle: 'Challenger',
                    sprite: PixelSprite.studentAvatarHead,
                    selected: _selectedRole == UserRole.student,
                    onTap: () => setState(() => _selectedRole = UserRole.student),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _RolePickTile(
                    title: 'Teacher',
                    subtitle: 'Quest Maker',
                    sprite: PixelSprite.teacherAvatarHead,
                    selected: _selectedRole == UserRole.teacher,
                    onTap: () => setState(() => _selectedRole = UserRole.teacher),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          PixelTextField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            labelText: 'Email',
            prefixIcon: const Icon(Icons.email_outlined),
            onChanged: (_) => ref.read(authProvider.notifier).clearError(),
          ),
          const SizedBox(height: 12),
          PixelTextField(
            controller: _passwordController,
            obscureText: true,
            labelText: 'Password',
            prefixIcon: const Icon(Icons.lock_outline),
            onChanged: (_) => ref.read(authProvider.notifier).clearError(),
            onSubmitted: (_) => _submit(),
          ),
          if (authState.errorMessage != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: tokens.danger.withValues(alpha: 0.12),
                border: Border.all(color: tokens.danger, width: 2),
              ),
              child: Text(
                authState.errorMessage!,
                style: PixelTheme.bodyStyle(13, color: tokens.danger, weight: FontWeight.w600),
              ),
            ),
          ],
          const SizedBox(height: 16),
          PixelButton(
            label: _isSignUp ? 'Sign Up' : 'Sign In',
            isLoading: authState.isLoading,
            expand: true,
            onPressed: authState.isLoading ? null : _submit,
          ),
          if (isCloud) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: Divider(color: tokens.border.withValues(alpha: 0.35))),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    'OR',
                    style: PixelTheme.displayStyle(10, color: tokens.mutedInk),
                  ),
                ),
                Expanded(child: Divider(color: tokens.border.withValues(alpha: 0.35))),
              ],
            ),
            const SizedBox(height: 14),
            PixelButton(
              key: const Key('google_sign_in_button'),
              label: _isSignUp ? 'Sign Up with Google' : 'Continue with Google',
              variant: PixelButtonVariant.outline,
              expand: true,
              icon: const _PixelGoogleGlyph(size: 18),
              onPressed: authState.isLoading
                  ? null
                  : () => ref.read(authProvider.notifier).signInWithGoogle(),
            ),
            if (_isSignUp) ...[
              const SizedBox(height: 6),
              Text(
                'Google sign-up creates a Student account. Teachers can sign up with email above.',
                textAlign: TextAlign.center,
                style: PixelTheme.bodyStyle(11, color: tokens.mutedInk),
              ),
            ],
          ],
          if (!isCloud) ...[
            const SizedBox(height: 16),
            Text(
              'Quick Local Demo',
              textAlign: TextAlign.center,
              style: PixelTheme.displayStyle(11, color: tokens.mutedInk),
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                final buttons = [
                  PixelButton(
                    label: 'Demo Teacher',
                    variant: PixelButtonVariant.secondary,
                    compact: true,
                    expand: true,
                    icon: const PixelSpriteIcon(PixelSprite.teacherAvatarHead, size: 16),
                    onPressed: authState.isLoading
                        ? null
                        : () => ref.read(authProvider.notifier).signIn(
                              email: 'teacher@eduquest.demo',
                              password: 'password123',
                            ),
                  ),
                  PixelButton(
                    label: 'Demo Student',
                    variant: PixelButtonVariant.gold,
                    compact: true,
                    expand: true,
                    icon: const PixelSpriteIcon(PixelSprite.studentAvatarHead, size: 16),
                    onPressed: authState.isLoading
                        ? null
                        : () => ref.read(authProvider.notifier).signIn(
                              email: 'student@eduquest.demo',
                              password: 'password123',
                            ),
                  ),
                ];
                // Side by side, a phone cuts the labels off.
                if (constraints.maxWidth < 340) {
                  return Column(
                    children: [buttons[0], const SizedBox(height: 8), buttons[1]],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: buttons[0]),
                    const SizedBox(width: 8),
                    Expanded(child: buttons[1]),
                  ],
                );
              },
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: authState.isLoading ? null : _resetDemo,
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              child: Text(
                'Reset demo data',
                style: PixelTheme.bodyStyle(12, color: tokens.mutedInk, weight: FontWeight.w700),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Center(
            child: Column(
              children: [
                TextButton(
                  onPressed: authState.isLoading
                      ? null
                      : () => ref.read(authProvider.notifier).continueAsGuest(),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  child: Text(
                    'Continue Offline Practice',
                    style: PixelTheme.bodyStyle(14, color: tokens.primary, weight: FontWeight.w700),
                  ),
                ),
                Text(
                  'Practice solo offline without an account',
                  style: PixelTheme.bodyStyle(11, color: tokens.mutedInk),
                ),
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  children: [
                    TextButton(
                      key: const Key('auth_privacy_link'),
                      onPressed: () => openExternalUrl('/privacy'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        'Privacy Policy',
                        style: PixelTheme.bodyStyle(11, color: tokens.mutedInk, weight: FontWeight.w600),
                      ),
                    ),
                    Text('·', style: PixelTheme.bodyStyle(11, color: tokens.mutedInk)),
                    TextButton(
                      key: const Key('auth_terms_link'),
                      onPressed: () => openExternalUrl('/terms'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        'Terms of Service',
                        style: PixelTheme.bodyStyle(11, color: tokens.mutedInk, weight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CrestCard extends StatelessWidget {
  const _CrestCard({required this.isCloud, required this.compact});

  final bool isCloud;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    if (compact) {
      return PixelPanel(
        color: tokens.surfaceAlt,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const PixelSpriteIcon(PixelSprite.shield, size: 32),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '16-Bit Quiz Guild',
                        style: PixelTheme.displayStyle(14, color: tokens.ink),
                      ),
                      Text(
                        isCloud ? 'Cloud Realm Connected' : 'Local Mode · Sample Code: EDU101',
                        style: PixelTheme.bodyStyle(12, color: tokens.mutedInk),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            PixelButton(
              key: const Key('auth_play_daily_quest_button'),
              label: 'Play Today\'s Daily Quest',
              variant: PixelButtonVariant.gold,
              compact: true,
              expand: true,
              icon: const PixelSpriteIcon(PixelSprite.crown, size: 16),
              onPressed: () => context.push('/daily'),
            ),
            const SizedBox(height: 8),
            PixelButton(
              key: const Key('auth_game_night_button'),
              label: 'Host / Join Game Night',
              variant: PixelButtonVariant.primary,
              compact: true,
              expand: true,
              icon: const PixelSpriteIcon(PixelSprite.trophy, size: 16),
              onPressed: () => context.push('/game-night'),
            ),
          ],
        ),
      );
    }

    return PixelPanel(
      color: tokens.surfaceAlt,
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PixelSceneBanner(
            desktopHeight: 72,
            mobileHeight: 72,
            showLocationTag: false,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const PixelSpriteIcon(PixelSprite.shield, size: 48),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('EduQuest', style: PixelTheme.displayStyle(24, color: tokens.primary)),
                    const SizedBox(height: 4),
                    PixelBadge(
                      compact: true,
                      color: isCloud ? tokens.success : tokens.gold,
                      textColor: isCloud ? Colors.white : tokens.onGold,
                      label: isCloud ? 'Cloud Mode' : 'Local Demo Mode',
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            'A 16-bit classroom RPG where teachers forge quests and students level up through timed quizzes.',
            style: PixelTheme.bodyStyle(15, color: tokens.ink, height: 1.5),
          ),
          const SizedBox(height: 20),
          _RolePreviewRow(
            sprite: PixelSprite.teacherAvatar,
            title: 'Teacher · Quest Maker',
            detail: 'Build MCQs, publish join codes, inspect student accuracy.',
          ),
          const SizedBox(height: 12),
          _RolePreviewRow(
            sprite: PixelSprite.studentAvatar,
            title: 'Student · Challenger',
            detail: 'Join quests by code, earn XP, keep daily streaks, unlock crests.',
          ),
          const SizedBox(height: 16),
          PixelButton(
            key: const Key('auth_play_daily_quest_button'),
            label: 'Play Today\'s Daily Quest',
            variant: PixelButtonVariant.gold,
            expand: true,
            icon: const PixelSpriteIcon(PixelSprite.crown, size: 18),
            onPressed: () => context.push('/daily'),
          ),
          const SizedBox(height: 6),
          Text(
            '5-stage Wordle-style trivia gauntlet · Zero signup required',
            style: PixelTheme.bodyStyle(12, color: tokens.mutedInk),
          ),
          const SizedBox(height: 10),
          PixelButton(
            key: const Key('auth_game_night_button'),
            label: 'Host / Join Game Night',
            variant: PixelButtonVariant.primary,
            expand: true,
            icon: const PixelSpriteIcon(PixelSprite.trophy, size: 18),
            onPressed: () => context.push('/game-night'),
          ),
          const SizedBox(height: 6),
          Text(
            'Live multiplayer friend trivia with PIN lobbies & AI Party Decks',
            style: PixelTheme.bodyStyle(12, color: tokens.mutedInk),
          ),
          if (!isCloud) ...[
            const SizedBox(height: 14),
            PixelBadge(
              leading: const PixelSpriteIcon(PixelSprite.key, size: 16),
              label: 'Sample Code: EDU101',
            ),
          ],
        ],
      ),
    );
  }
}

class _RolePreviewRow extends StatelessWidget {
  const _RolePreviewRow({
    required this.sprite,
    required this.title,
    required this.detail,
  });

  final PixelSprite sprite;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: tokens.surface,
            border: Border.all(color: tokens.border, width: 2),
          ),
          child: PixelSpriteIcon(sprite, size: 24),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: PixelTheme.displayStyle(12, color: tokens.ink)),
              const SizedBox(height: 2),
              Text(detail, style: PixelTheme.bodyStyle(13, color: tokens.mutedInk)),
            ],
          ),
        ),
      ],
    );
  }
}

class _RolePickTile extends StatelessWidget {
  const _RolePickTile({
    required this.title,
    required this.subtitle,
    required this.sprite,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final PixelSprite sprite;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    return PixelPanel(
      color: selected ? tokens.gold.withValues(alpha: 0.28) : tokens.surface,
      borderColor: selected ? tokens.primary : tokens.border,
      shadowOffset: selected ? const Offset(2, 2) : const Offset(4, 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      onTap: onTap,
      child: Row(
        children: [
          PixelSpriteIcon(sprite, size: 24),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: PixelTheme.displayStyle(12, color: tokens.ink)),
                Text(
                  subtitle,
                  style: PixelTheme.bodyStyle(
                    11,
                    color: selected ? tokens.ink.withValues(alpha: 0.78) : tokens.mutedInk,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Crisp 12x12 pixel-art Google "G" emblem matching EduQuest's zero-mixel grid.
class _PixelGoogleGlyph extends StatelessWidget {
  const _PixelGoogleGlyph({this.size = 18});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _PixelGoogleGlyphPainter()),
    );
  }
}

class _PixelGoogleGlyphPainter extends CustomPainter {
  static const List<String> _grid = [
    '...RRRRRR...',
    '..RRRRRRRR..',
    '.RR......RR.',
    '.YY.........',
    'YY..........',
    'YY....BBBBBB',
    'YY....BBBBBB',
    'GG........BB',
    '.GG......BB.',
    '.GGGG..BBBB.',
    '..GGGGGGGG..',
    '...GGGGGG...',
  ];

  static const Map<String, Color> _colors = {
    'R': Color(0xFFEA4335),
    'Y': Color(0xFFFBBC05),
    'G': Color(0xFF34A853),
    'B': Color(0xFF4285F4),
  };

  @override
  void paint(Canvas canvas, Size size) {
    final rows = _grid.length;
    final cols = _grid.first.length;
    final cellW = size.width / cols;
    final cellH = size.height / rows;
    final paint = Paint()..isAntiAlias = false;

    for (var r = 0; r < rows; r++) {
      final row = _grid[r];
      for (var c = 0; c < cols; c++) {
        final color = _colors[row[c]];
        if (color == null) continue;
        paint.color = color;
        canvas.drawRect(
          Rect.fromLTWH(c * cellW, r * cellH, cellW + 0.3, cellH + 0.3),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
