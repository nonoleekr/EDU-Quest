import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/app_user.dart';
import '../models/live_room.dart';
import '../models/quiz.dart';
import '../models/study_guide.dart';
import '../providers/auth_provider.dart';
import '../services/pending_join_storage.dart';
import '../utils/invite_link.dart';
import '../views/ai/ai_study_forge_view.dart';
import '../views/ai/study_guide_viewer_view.dart';
import '../views/auth/auth_view.dart';
import '../views/daily/daily_quest_view.dart';
import '../views/game_night/game_night_hub_view.dart';
import '../views/game_night/live_room_view.dart';
import '../views/join_quiz_view.dart';
import '../views/teacher/question_manager_view.dart';
import '../views/teacher/quiz_analytics_view.dart';
import '../views/teacher/quiz_editor_view.dart';
import '../widgets/navigation_shell.dart';

/// Optional arguments passed via `GoRouterState.extra` when opening AI Study Forge.
class AiStudyForgeRouteArgs {
  const AiStudyForgeRouteArgs({
    this.initialQuizId,
    this.onStartSoloPractice,
  });

  final String? initialQuizId;
  final VoidCallback? onStartSoloPractice;
}

/// Arguments passed via `GoRouterState.extra` when opening a Study Tome viewer.
class StudyTomeRouteArgs {
  const StudyTomeRouteArgs({
    required this.guide,
    this.onStartSoloPractice,
  });

  final StudyGuide guide;
  final VoidCallback? onStartSoloPractice;
}

/// Arguments passed via `GoRouterState.extra` when entering a Game Night room.
class LiveRoomRouteArgs {
  const LiveRoomRouteArgs({
    required this.initialRoom,
    required this.currentUserId,
    required this.currentDisplayName,
  });

  final LiveRoomState initialRoom;
  final String currentUserId;
  final String currentDisplayName;
}

String _homeFor(String? userId, UserRole? role) {
  if (userId == null || role == null) return '/auth';
  return role == UserRole.teacher ? '/teacher' : '/student';
}

/// Redirects to the signed-in user's home page (or `/auth`) after the first
/// frame when a route is restored via browser Forward/history without its
/// in-memory `state.extra`.
class _MissingRouteDataRedirect extends ConsumerStatefulWidget {
  const _MissingRouteDataRedirect();

  @override
  ConsumerState<_MissingRouteDataRedirect> createState() =>
      _MissingRouteDataRedirectState();
}

class _MissingRouteDataRedirectState
    extends ConsumerState<_MissingRouteDataRedirect> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final user = ref.read(authProvider).user;
      final target = _homeFor(user?.id, user?.role);
      GoRouter.maybeOf(context)?.go(target);
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
}

/// Builds a route that requires typed `state.extra`, safely redirecting to the
/// user's home page instead of throwing when `extra` is missing or wrong (e.g.
/// after browser Back → Forward).
@visibleForTesting
Widget buildExtraGuardedRoute(String path, Object? extra) {
  switch (path) {
    case '/game-night/room/:roomId':
      if (extra is LiveRoomRouteArgs) {
        return LiveRoomView(
          initialRoom: extra.initialRoom,
          currentUserId: extra.currentUserId,
          currentDisplayName: extra.currentDisplayName,
        );
      }
      return const _MissingRouteDataRedirect();
    case '/teacher/quiz/edit':
      if (extra is Quiz) return QuizEditorView(existingQuiz: extra);
      return const _MissingRouteDataRedirect();
    case '/teacher/quiz/questions':
      if (extra is Quiz) return QuestionManagerView(quiz: extra);
      return const _MissingRouteDataRedirect();
    case '/teacher/quiz/results':
      if (extra is Quiz) return QuizAnalyticsView(quiz: extra);
      return const _MissingRouteDataRedirect();
    case '/study-tome':
      if (extra is StudyTomeRouteArgs) {
        return StudyGuideViewerView(
          guide: extra.guide,
          onStartSoloPractice: extra.onStartSoloPractice,
        );
      }
      if (extra is StudyGuide) {
        return StudyGuideViewerView(guide: extra);
      }
      return const _MissingRouteDataRedirect();
    default:
      return const _MissingRouteDataRedirect();
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  // Reflect `context.push(...)` in browser history & URL so browser Back stays
  // inside EduQuest and returns to the exact page that opened each screen.
  GoRouter.optionURLReflectsImperativeAPIs = true;

  final refreshNotifier = ValueNotifier<int>(0);
  ref.listen(
    authProvider.select(
      (s) => (
        s.user?.id,
        s.user?.role,
        s.isRestoringSession,
        s.hasSessionRestoreError,
      ),
    ),
    (_, _) => refreshNotifier.value++,
  );

  final router = GoRouter(
    initialLocation: '/auth',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final auth = ref.read(authProvider);
      if (auth.isRestoringSession || auth.hasSessionRestoreError) {
        return null;
      }

      final userId = auth.user?.id;
      final role = auth.user?.role;
      final loc = state.matchedLocation;
      final onAuthPage = loc == '/auth';
      final onPublicGameRoute = loc == '/daily' || loc == '/game-night';
      final isRoomRoute = loc.startsWith('/game-night/room/');
      final isJoinRoute = loc.startsWith('/join/');

      // If in-memory page arguments are missing (e.g. after a hard browser refresh),
      // redirect to the appropriate home page instead of showing an error screen.
      if (isRoomRoute && state.extra is! LiveRoomRouteArgs) {
        return _homeFor(userId, role);
      }
      if (loc == '/study-tome' &&
          state.extra is! StudyTomeRouteArgs &&
          state.extra is! StudyGuide) {
        return _homeFor(userId, role);
      }
      if ((loc == '/teacher/quiz/edit' ||
              loc == '/teacher/quiz/questions' ||
              loc == '/teacher/quiz/results') &&
          state.extra is! Quiz) {
        return _homeFor(userId, role);
      }

      // Daily Quest & Game Night are playable with zero signup (guest) or signed in.
      if (onPublicGameRoute || isRoomRoute) return null;

      if (userId == null || role == null) {
        if (isJoinRoute) {
          final code = normalizeJoinCode(state.pathParameters['code'] ?? '');
          if (code.isNotEmpty) {
            PendingJoinStorage.write(code);
            return '/auth?join=$code';
          }
          return '/auth';
        }
        return onAuthPage ? null : '/auth';
      }

      final isTeacher = role == UserRole.teacher;
      final targetHome = isTeacher ? '/teacher' : '/student';
      if (onAuthPage) {
        final rawPending = state.uri.queryParameters['join'] ?? PendingJoinStorage.read();
        final pendingCode = rawPending == null ? '' : normalizeJoinCode(rawPending);
        if (pendingCode.isNotEmpty && !isTeacher) {
          return '/join/$pendingCode';
        }
        if (isTeacher && pendingCode.isNotEmpty) {
          PendingJoinStorage.write(null);
        }
        return targetHome;
      }
      if (isJoinRoute) return null;
      if (isTeacher && loc == '/student') return '/teacher';
      if (!isTeacher && (loc == '/teacher' || loc.startsWith('/teacher/'))) {
        return '/student';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/auth',
        builder: (context, state) {
          final rawJoin = state.uri.queryParameters['join'] ?? PendingJoinStorage.read();
          final joinCode = rawJoin == null ? '' : normalizeJoinCode(rawJoin);
          return AuthView(pendingJoinCode: joinCode.isEmpty ? null : joinCode);
        },
      ),
      GoRoute(
        path: '/join/:code',
        builder: (context, state) => JoinQuizView(
          code: state.pathParameters['code'] ?? '',
        ),
      ),
      GoRoute(
        path: '/daily',
        builder: (context, state) => const DailyQuestView(),
      ),
      GoRoute(
        path: '/game-night',
        builder: (context, state) => const GameNightHubView(),
      ),
      GoRoute(
        path: '/game-night/room/:roomId',
        builder: (context, state) =>
            buildExtraGuardedRoute('/game-night/room/:roomId', state.extra),
      ),
      GoRoute(
        path: '/teacher',
        builder: (context, state) => const TeacherNavigationShell(),
      ),
      GoRoute(
        path: '/teacher/quiz/new',
        builder: (context, state) => const QuizEditorView(),
      ),
      GoRoute(
        path: '/teacher/quiz/edit',
        builder: (context, state) =>
            buildExtraGuardedRoute('/teacher/quiz/edit', state.extra),
      ),
      GoRoute(
        path: '/teacher/quiz/questions',
        builder: (context, state) =>
            buildExtraGuardedRoute('/teacher/quiz/questions', state.extra),
      ),
      GoRoute(
        path: '/teacher/quiz/results',
        builder: (context, state) =>
            buildExtraGuardedRoute('/teacher/quiz/results', state.extra),
      ),
      GoRoute(
        path: '/student',
        builder: (context, state) => MainNavigationShell(
          initialTabIndex: state.uri.queryParameters['tab'] == 'quiz' ? 1 : 0,
        ),
      ),
      GoRoute(
        path: '/ai-forge',
        builder: (context, state) {
          final extra = state.extra;
          final args = extra is AiStudyForgeRouteArgs ? extra : null;
          return AiStudyForgeView(
            initialQuizId: args?.initialQuizId ?? state.uri.queryParameters['quizId'],
            onStartSoloPractice: args?.onStartSoloPractice,
          );
        },
      ),
      GoRoute(
        path: '/study-tome',
        builder: (context, state) =>
            buildExtraGuardedRoute('/study-tome', state.extra),
      ),
    ],
  );

  ref.onDispose(() {
    router.dispose();
    refreshNotifier.dispose();
  });

  return router;
});
