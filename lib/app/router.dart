import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/app_user.dart';
import '../models/live_room.dart';
import '../models/quiz.dart';
import '../models/study_guide.dart';
import '../providers/auth_provider.dart';
import '../views/ai/ai_study_forge_view.dart';
import '../views/ai/study_guide_viewer_view.dart';
import '../views/auth/auth_view.dart';
import '../views/daily/daily_quest_view.dart';
import '../views/game_night/game_night_hub_view.dart';
import '../views/game_night/live_room_view.dart';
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
        return onAuthPage ? null : '/auth';
      }

      final isTeacher = role == UserRole.teacher;
      final targetHome = isTeacher ? '/teacher' : '/student';
      if (onAuthPage) return targetHome;
      if (isTeacher && loc == '/student') return '/teacher';
      if (!isTeacher && (loc == '/teacher' || loc.startsWith('/teacher/'))) {
        return '/student';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/auth',
        builder: (context, state) => const AuthView(),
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
        builder: (context, state) {
          final args = state.extra as LiveRoomRouteArgs;
          return LiveRoomView(
            initialRoom: args.initialRoom,
            currentUserId: args.currentUserId,
            currentDisplayName: args.currentDisplayName,
          );
        },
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
        builder: (context, state) {
          final quiz = state.extra as Quiz;
          return QuizEditorView(existingQuiz: quiz);
        },
      ),
      GoRoute(
        path: '/teacher/quiz/questions',
        builder: (context, state) {
          final quiz = state.extra as Quiz;
          return QuestionManagerView(quiz: quiz);
        },
      ),
      GoRoute(
        path: '/teacher/quiz/results',
        builder: (context, state) {
          final quiz = state.extra as Quiz;
          return QuizAnalyticsView(quiz: quiz);
        },
      ),
      GoRoute(
        path: '/student',
        builder: (context, state) => const MainNavigationShell(),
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
        builder: (context, state) {
          final extra = state.extra;
          if (extra is StudyTomeRouteArgs) {
            return StudyGuideViewerView(
              guide: extra.guide,
              onStartSoloPractice: extra.onStartSoloPractice,
            );
          }
          final guide = extra as StudyGuide;
          return StudyGuideViewerView(guide: guide);
        },
      ),
    ],
  );

  ref.onDispose(() {
    router.dispose();
    refreshNotifier.dispose();
  });

  return router;
});
