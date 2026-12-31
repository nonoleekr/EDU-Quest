import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth_provider.dart';
import '../providers/preferences_provider.dart';
import '../providers/profile_provider.dart';
import '../providers/quiz_providers.dart';
import '../services/browser_leave_guard.dart';
import '../services/chiptune_sfx_service.dart';
import '../theme/pixel_theme.dart';
import '../views/dashboard_view.dart';
import '../views/leaderboard_view.dart';
import '../views/profile_view.dart';
import '../views/quiz_view.dart';
import '../views/teacher/teacher_quizzes_view.dart';
import 'pixel/pixel_badge.dart';
import 'pixel/pixel_button.dart';
import 'pixel/pixel_sprites.dart';

/// Shared AppBar actions: optional 8-bit SFX toggle, Light/Dark theme toggle,
/// and optional custom trailing widgets.
class PixelHudActions extends ConsumerWidget {
  const PixelHudActions({
    super.key,
    this.extraActions = const [],
  });

  final List<Widget> extraActions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = ref.watch(themeModeProvider) == ThemeMode.dark;
    final sfxOn = ref.watch(sfxEnabledProvider);
    final tokens = context.pixel;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ...extraActions,
        IconButton(
          key: const Key('sfx_toggle_button'),
          tooltip: sfxOn ? 'Mute 8-bit SFX' : 'Enable 8-bit SFX',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: () {
            final next = !sfxOn;
            ref.read(sfxEnabledProvider.notifier).state = next;
            if (next) {
              ref.read(sfxServiceProvider).play(PixelSfx.tap);
            }
          },
          icon: PixelSpriteIcon(
            sfxOn ? PixelSprite.speakerOn : PixelSprite.speakerOff,
            size: 20,
          ),
        ),
        IconButton(
          key: const Key('theme_toggle_button'),
          tooltip: isDark ? 'Switch to Daylight Scroll' : 'Switch to Dungeon Night',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: () {
            ref.read(sfxServiceProvider).play(PixelSfx.tap);
            ref.read(themeModeProvider.notifier).state =
                isDark ? ThemeMode.light : ThemeMode.dark;
          },
          icon: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: tokens.surface.withValues(alpha: 0.2),
              border: Border.all(color: tokens.onPrimary.withValues(alpha: 0.5), width: 1.5),
            ),
            child: PixelSpriteIcon(
              isDark ? PixelSprite.sun : PixelSprite.moon,
              size: 18,
            ),
          ),
        ),
      ],
    );
  }
}

class _NavDestination {
  const _NavDestination({
    required this.label,
    required this.sprite,
  });

  final String label;
  final PixelSprite sprite;
}

class _AdaptivePixelScaffold extends StatelessWidget {
  const _AdaptivePixelScaffold({
    required this.title,
    this.narrowTitle,
    required this.titleSprite,
    required this.destinations,
    required this.currentIndex,
    required this.onSelect,
    required this.body,
    this.hudActions = const [],
    this.onSignOut,
  });

  final String title;
  final String? narrowTitle;
  final PixelSprite titleSprite;
  final List<_NavDestination> destinations;
  final int currentIndex;
  final ValueChanged<int> onSelect;
  final Widget body;
  final List<Widget> hudActions;
  final VoidCallback? onSignOut;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;

    return LayoutBuilder(
      builder: (context, constraints) {
        final useRail = constraints.maxWidth >= 840;
        final isNarrow = constraints.maxWidth < 480;
        final resolvedTitle =
            (isNarrow && narrowTitle != null) ? narrowTitle! : title;

        return Scaffold(
          appBar: AppBar(
            title: Row(
              children: [
                PixelSpriteIcon(titleSprite, size: 24),
                SizedBox(width: isNarrow ? 6 : 10),
                Flexible(
                  child: Text(
                    resolvedTitle,
                    overflow: TextOverflow.ellipsis,
                    style: PixelTheme.displayStyle(isNarrow ? 15 : 18, color: tokens.onPrimary),
                  ),
                ),
              ],
            ),
            actions: [
              PixelHudActions(
                extraActions: [
                  ...hudActions,
                  // Phones have no room for this beside the name; Profile has it too.
                  if (onSignOut != null && !isNarrow)
                    IconButton(
                      tooltip: 'Sign Out',
                      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                      icon: const Icon(Icons.logout),
                      onPressed: onSignOut,
                    ),
                ],
              ),
              const SizedBox(width: 4),
            ],
          ),
          // Always keep `body` in the same Row slot so resizing across 840px
          // never unmounts/resets an active QuizView!
          body: Row(
            children: [
              if (useRail)
                _PixelNavigationRail(
                  destinations: destinations,
                  currentIndex: currentIndex,
                  onSelect: onSelect,
                ),
              Expanded(child: body),
            ],
          ),
          bottomNavigationBar: useRail
              ? null
              : _PixelBottomNavBar(
                  destinations: destinations,
                  currentIndex: currentIndex,
                  onSelect: onSelect,
                ),
        );
      },
    );
  }
}

class _PixelNavigationRail extends StatelessWidget {
  const _PixelNavigationRail({
    required this.destinations,
    required this.currentIndex,
    required this.onSelect,
  });

  final List<_NavDestination> destinations;
  final int currentIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    return Container(
      key: const Key('pixel_navigation_rail'),
      width: 124,
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(right: BorderSide(color: tokens.border, width: 2)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 12),
          for (var i = 0; i < destinations.length; i++)
            _NavItemButton(
              destination: destinations[i],
              selected: i == currentIndex,
              onTap: () => onSelect(i),
              vertical: true,
            ),
        ],
      ),
    );
  }
}

class _PixelBottomNavBar extends StatelessWidget {
  const _PixelBottomNavBar({
    required this.destinations,
    required this.currentIndex,
    required this.onSelect,
  });

  final List<_NavDestination> destinations;
  final int currentIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    return Container(
      key: const Key('pixel_bottom_nav'),
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(top: BorderSide(color: tokens.border, width: 2)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 70,
          child: Row(
            children: [
              for (var i = 0; i < destinations.length; i++)
                Expanded(
                  child: _NavItemButton(
                    destination: destinations[i],
                    selected: i == currentIndex,
                    onTap: () => onSelect(i),
                    vertical: false,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItemButton extends ConsumerWidget {
  const _NavItemButton({
    required this.destination,
    required this.selected,
    required this.onTap,
    required this.vertical,
  });

  final _NavDestination destination;
  final bool selected;
  final VoidCallback onTap;
  final bool vertical;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.pixel;
    final bg = selected ? tokens.gold.withValues(alpha: 0.28) : Colors.transparent;
    final border = selected
        ? Border.all(color: tokens.border, width: 2)
        : Border.all(color: Colors.transparent, width: 2);

    return InkWell(
      onTap: () {
        ref.read(sfxServiceProvider).play(PixelSfx.tap);
        onTap();
      },
      child: Container(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        margin: vertical
            ? const EdgeInsets.symmetric(horizontal: 10, vertical: 6)
            : const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
        decoration: BoxDecoration(color: bg, border: border),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            PixelSpriteIcon(
              destination.sprite,
              size: 20,
              silhouette: !selected,
            ),
            const SizedBox(height: 3),
            Text(
              destination.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PixelTheme.displayStyle(
                10,
                color: selected ? tokens.ink : tokens.mutedInk,
                weight: selected ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Student navigation shell (Home / Join Quiz, Quiz, Rankings, Profile).
class MainNavigationShell extends ConsumerStatefulWidget {
  const MainNavigationShell({super.key});

  @override
  ConsumerState<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends ConsumerState<MainNavigationShell> {
  int _currentTabIndex = 0;

  Future<void> _selectTab(int nextIndex) async {
    if (nextIndex == _currentTabIndex) return;
    if (_currentTabIndex == 1 && nextIndex != 1 && ref.read(quizInProgressProvider)) {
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
      if (leave != true || !mounted) return;
      BrowserLeaveGuard.setEnabled(false);
      ref.read(quizInProgressProvider.notifier).state = false;
      ref.read(activeStudentQuizProvider.notifier).state = null;
      ref.read(activeCustomPracticeProvider.notifier).state = null;
    }
    setState(() => _currentTabIndex = nextIndex);
  }

  @override
  Widget build(BuildContext context) {
    final streak = ref.watch(profileProvider.select((p) => p.streak));
    final user = ref.watch(authProvider).user;
    final tokens = context.pixel;
    final streakText = streak == 1 ? '1 Day' : '$streak Days';

    final appViews = [
      DashboardView(
        onStartQuiz: () => setState(() => _currentTabIndex = 1),
      ),
      QuizView(
        onExitToHome: () => setState(() => _currentTabIndex = 0),
      ),
      const LeaderboardView(),
      const ProfileView(),
    ];

    const destinations = [
      _NavDestination(label: 'Home', sprite: PixelSprite.compass),
      _NavDestination(label: 'Quiz', sprite: PixelSprite.scroll),
      _NavDestination(label: 'Rankings', sprite: PixelSprite.trophy),
      _NavDestination(label: 'Profile', sprite: PixelSprite.studentAvatar),
    ];

    return _AdaptivePixelScaffold(
      title: 'EduQuest',
      titleSprite: PixelSprite.shield,
      destinations: destinations,
      currentIndex: _currentTabIndex,
      onSelect: _selectTab,
      body: appViews[_currentTabIndex],
      onSignOut: user == null
          ? null
          : () {
              BrowserLeaveGuard.setEnabled(false);
              ref.read(quizInProgressProvider.notifier).state = false;
              ref.read(authProvider.notifier).signOut();
            },
      hudActions: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: PixelBadge(
            compact: true,
            color: tokens.surface,
            textColor: tokens.ink,
            leading: const PixelSpriteIcon(PixelSprite.flame, size: 16),
            label: streakText,
          ),
        ),
      ],
    );
  }
}

/// Teacher navigation shell (My Quizzes, Student Rankings, Profile).
class TeacherNavigationShell extends ConsumerStatefulWidget {
  const TeacherNavigationShell({super.key});

  @override
  ConsumerState<TeacherNavigationShell> createState() => _TeacherNavigationShellState();
}

class _TeacherNavigationShellState extends ConsumerState<TeacherNavigationShell> {
  int _currentTabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;

    const teacherViews = [
      TeacherQuizzesView(),
      LeaderboardView(),
      ProfileView(),
    ];

    const destinations = [
      _NavDestination(label: 'My Quizzes', sprite: PixelSprite.scroll),
      _NavDestination(label: 'Rankings', sprite: PixelSprite.trophy),
      _NavDestination(label: 'Profile', sprite: PixelSprite.teacherAvatar),
    ];

    return _AdaptivePixelScaffold(
      title: 'EduQuest · Teacher',
      narrowTitle: 'EduQuest',
      titleSprite: PixelSprite.teacherAvatar,
      destinations: destinations,
      currentIndex: _currentTabIndex,
      onSelect: (index) => setState(() => _currentTabIndex = index),
      body: teacherViews[_currentTabIndex],
      onSignOut: user == null
          ? null
          : () {
              BrowserLeaveGuard.setEnabled(false);
              ref.read(quizInProgressProvider.notifier).state = false;
              ref.read(authProvider.notifier).signOut();
            },
    );
  }
}
