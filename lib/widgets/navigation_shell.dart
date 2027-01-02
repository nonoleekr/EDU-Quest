import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/router.dart';
import '../providers/auth_provider.dart';
import '../providers/preferences_provider.dart';
import '../providers/profile_provider.dart';
import '../providers/quiz_providers.dart';
import '../services/browser_leave_guard.dart';
import '../services/chiptune_sfx_service.dart';
import '../theme/pixel_theme.dart';
import '../views/ai/ai_study_forge_view.dart';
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
              isDark ? PixelSprite.moon : PixelSprite.sun,
              size: 20,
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
    this.bottomLabel,
    required this.sprite,
    this.tileKey,
    this.tabIndex,
  });

  final String label;
  final String? bottomLabel;
  final PixelSprite sprite;
  final Key? tileKey;

  /// Null when this destination triggers a pushed route (such as AI Study Forge)
  /// instead of switching shell tabs.
  final int? tabIndex;
}

class _AdaptivePixelScaffold extends StatelessWidget {
  const _AdaptivePixelScaffold({
    required this.title,
    this.narrowTitle,
    required this.titleSprite,
    required this.destinations,
    required this.currentIndex,
    required this.onSelectDestination,
    required this.body,
    this.hudActions = const [],
    this.onSignOut,
  });

  final String title;
  final String? narrowTitle;
  final PixelSprite titleSprite;
  final List<_NavDestination> destinations;
  final int currentIndex;
  final ValueChanged<_NavDestination> onSelectDestination;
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
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (useRail)
                _PixelNavigationRail(
                  destinations: destinations,
                  currentIndex: currentIndex,
                  onSelectDestination: onSelectDestination,
                ),
              Expanded(child: body),
            ],
          ),
          bottomNavigationBar: useRail
              ? null
              : _PixelBottomNavBar(
                  destinations: destinations,
                  currentIndex: currentIndex,
                  onSelectDestination: onSelectDestination,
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
    required this.onSelectDestination,
  });

  static const double railWidth = 124;
  static const double tileSize = 92;

  final List<_NavDestination> destinations;
  final int currentIndex;
  final ValueChanged<_NavDestination> onSelectDestination;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    return Container(
      key: const Key('pixel_navigation_rail'),
      width: railWidth,
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(right: BorderSide(color: tokens.border, width: 2)),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: SizedBox(
          width: double.infinity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              for (final dest in destinations)
                _NavItemButton(
                  destination: dest,
                  selected: dest.tabIndex != null && dest.tabIndex == currentIndex,
                  onTap: () => onSelectDestination(dest),
                  vertical: true,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PixelBottomNavBar extends StatelessWidget {
  const _PixelBottomNavBar({
    required this.destinations,
    required this.currentIndex,
    required this.onSelectDestination,
  });

  final List<_NavDestination> destinations;
  final int currentIndex;
  final ValueChanged<_NavDestination> onSelectDestination;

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
              for (final dest in destinations)
                Expanded(
                  child: _NavItemButton(
                    destination: dest,
                    selected: dest.tabIndex != null && dest.tabIndex == currentIndex,
                    onTap: () => onSelectDestination(dest),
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

    if (vertical) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: SizedBox(
          key: destination.tileKey,
          width: _PixelNavigationRail.tileSize,
          height: _PixelNavigationRail.tileSize,
          child: Material(
            color: bg,
            child: InkWell(
              onTap: () {
                ref.read(sfxServiceProvider).play(PixelSfx.tap);
                onTap();
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                decoration: BoxDecoration(border: border),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    PixelSpriteIcon(
                      destination.sprite,
                      size: 22,
                      silhouette: !selected,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      destination.label,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: PixelTheme.displayStyle(
                        9.5,
                        color: selected ? tokens.ink : tokens.mutedInk,
                        weight: selected ? FontWeight.w700 : FontWeight.w400,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final compactLabel = destination.bottomLabel ?? destination.label;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
      child: Material(
        color: bg,
        child: InkWell(
          key: destination.tileKey,
          onTap: () {
            ref.read(sfxServiceProvider).play(PixelSfx.tap);
            onTap();
          },
          child: Container(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            decoration: BoxDecoration(border: border),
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
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    compactLabel,
                    maxLines: 1,
                    softWrap: false,
                    style: PixelTheme.displayStyle(
                      9.5,
                      color: selected ? tokens.ink : tokens.mutedInk,
                      weight: selected ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Student navigation shell (Home / Join Quiz, Quiz, AI Study Forge, Rankings, Profile).
class MainNavigationShell extends ConsumerStatefulWidget {
  const MainNavigationShell({super.key, this.initialTabIndex = 0});

  final int initialTabIndex;

  @override
  ConsumerState<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends ConsumerState<MainNavigationShell> {
  late int _currentTabIndex = widget.initialTabIndex;

  @override
  void didUpdateWidget(covariant MainNavigationShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTabIndex != oldWidget.initialTabIndex &&
        widget.initialTabIndex != _currentTabIndex) {
      _currentTabIndex = widget.initialTabIndex;
    }
  }

  Future<bool> _confirmLeaveActiveQuizIfNeeded() async {
    if (_currentTabIndex != 1 || !ref.read(quizInProgressProvider)) {
      return true;
    }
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
    if (leave != true || !mounted) return false;
    BrowserLeaveGuard.setEnabled(false);
    ref.read(quizInProgressProvider.notifier).state = false;
    ref.read(activeStudentQuizProvider.notifier).state = null;
    ref.read(activeCustomPracticeProvider.notifier).state = null;
    return true;
  }

  Future<void> _selectTab(int nextIndex) async {
    if (nextIndex == _currentTabIndex) return;
    if (!await _confirmLeaveActiveQuizIfNeeded()) return;
    if (!mounted) return;
    setState(() => _currentTabIndex = nextIndex);
  }

  Future<void> _openAiStudyForge() async {
    final wasInActiveQuiz = _currentTabIndex == 1 && ref.read(quizInProgressProvider);
    if (!await _confirmLeaveActiveQuizIfNeeded()) return;
    if (!mounted) return;
    if (wasInActiveQuiz) {
      setState(() => _currentTabIndex = 0);
    }

    void onStartSoloPractice() {
      if (!mounted) return;
      if (_currentTabIndex != 1) {
        setState(() => _currentTabIndex = 1);
        return;
      }
      // Already on the Quiz tab: close the old quiz page first so a new one starts.
      setState(() => _currentTabIndex = 0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _currentTabIndex = 1);
      });
    }

    final router = GoRouter.maybeOf(context);
    if (router != null) {
      await router.push(
        '/ai-forge',
        extra: AiStudyForgeRouteArgs(onStartSoloPractice: onStartSoloPractice),
      );
    } else {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AiStudyForgeView(onStartSoloPractice: onStartSoloPractice),
        ),
      );
    }
  }

  Future<void> _handleDestination(_NavDestination dest) async {
    if (dest.tabIndex != null) {
      await _selectTab(dest.tabIndex!);
    } else {
      await _openAiStudyForge();
    }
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
        showCategoryPicker: true,
        onExitToHome: () => setState(() => _currentTabIndex = 0),
      ),
      const LeaderboardView(),
      const ProfileView(),
    ];

    const destinations = [
      _NavDestination(
        label: 'Home',
        sprite: PixelSprite.compass,
        tileKey: Key('nav_tile_home'),
        tabIndex: 0,
      ),
      _NavDestination(
        label: 'Quiz',
        sprite: PixelSprite.scroll,
        tileKey: Key('nav_tile_quiz'),
        tabIndex: 1,
      ),
      _NavDestination(
        label: 'AI Study Forge',
        bottomLabel: 'Forge',
        sprite: PixelSprite.spark,
        tileKey: Key('nav_tile_forge'),
      ),
      _NavDestination(
        label: 'Rankings',
        sprite: PixelSprite.trophy,
        tileKey: Key('nav_tile_rankings'),
        tabIndex: 2,
      ),
      _NavDestination(
        label: 'Profile',
        tileKey: Key('nav_tile_profile'),
        sprite: PixelSprite.studentAvatarHead,
        tabIndex: 3,
      ),
    ];

    return _AdaptivePixelScaffold(
      title: 'EduQuest',
      titleSprite: PixelSprite.shield,
      destinations: destinations,
      currentIndex: _currentTabIndex,
      onSelectDestination: _handleDestination,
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

/// Teacher navigation shell (My Quizzes, AI Study Forge, Student Rankings, Profile).
class TeacherNavigationShell extends ConsumerStatefulWidget {
  const TeacherNavigationShell({super.key});

  @override
  ConsumerState<TeacherNavigationShell> createState() => _TeacherNavigationShellState();
}

class _TeacherNavigationShellState extends ConsumerState<TeacherNavigationShell> {
  int _currentTabIndex = 0;

  Future<void> _openAiStudyForge() async {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      await router.push('/ai-forge');
    } else {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const AiStudyForgeView()),
      );
    }
    if (!mounted) return;
    ref.invalidate(teacherQuizzesProvider);
  }

  Future<void> _handleDestination(_NavDestination dest) async {
    if (dest.tabIndex != null) {
      setState(() => _currentTabIndex = dest.tabIndex!);
    } else {
      await _openAiStudyForge();
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;

    const teacherViews = [
      TeacherQuizzesView(),
      LeaderboardView(),
      ProfileView(),
    ];

    const destinations = [
      _NavDestination(
        label: 'My Quizzes',
        sprite: PixelSprite.scroll,
        tileKey: Key('nav_tile_my_quizzes'),
        tabIndex: 0,
      ),
      _NavDestination(
        label: 'AI Study Forge',
        bottomLabel: 'Forge',
        sprite: PixelSprite.spark,
        tileKey: Key('nav_tile_forge'),
      ),
      _NavDestination(
        label: 'Rankings',
        sprite: PixelSprite.trophy,
        tileKey: Key('nav_tile_rankings'),
        tabIndex: 1,
      ),
      _NavDestination(
        label: 'Profile',
        sprite: PixelSprite.teacherAvatarHead,
        tileKey: Key('nav_tile_profile'),
        tabIndex: 2,
      ),
    ];

    return _AdaptivePixelScaffold(
      title: 'EduQuest · Teacher',
      narrowTitle: 'EduQuest',
      titleSprite: PixelSprite.teacherAvatarHead,
      destinations: destinations,
      currentIndex: _currentTabIndex,
      onSelectDestination: _handleDestination,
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
