import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/app_user.dart';
import '../models/study_guide.dart';
import '../providers/auth_provider.dart';
import '../views/ai/ai_study_forge_view.dart';
import '../views/ai/study_guide_viewer_view.dart';
import '../views/auth/auth_view.dart';
import '../views/daily/daily_quest_view.dart';
import '../views/game_night/game_night_hub_view.dart';
import '../widgets/navigation_shell.dart';

final routerProvider = Provider<GoRouter>((ref) {
  // Only rebuild the router when identity or role changes — not when XP/streak
  // stats update mid-quiz.
  final identity = ref.watch(
    authProvider.select((s) => (s.user?.id, s.user?.role)),
  );
  final userId = identity.$1;
  final role = identity.$2;

  return GoRouter(
    initialLocation: '/auth',
    redirect: (context, state) {
      final onAuthPage = state.matchedLocation == '/auth';
      final onPublicGameRoute =
          state.matchedLocation == '/daily' || state.matchedLocation == '/game-night';

      // Daily Quest & Game Night are playable with zero signup (guest) or signed in.
      if (onPublicGameRoute) return null;

      if (userId == null || role == null) {
        return onAuthPage ? null : '/auth';
      }

      final isTeacher = role == UserRole.teacher;
      final targetHome = isTeacher ? '/teacher' : '/student';
      if (onAuthPage) return targetHome;
      if (isTeacher && state.matchedLocation == '/student') return '/teacher';
      if (!isTeacher && state.matchedLocation == '/teacher') return '/student';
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
        path: '/teacher',
        builder: (context, state) => const TeacherNavigationShell(),
      ),
      GoRoute(
        path: '/student',
        builder: (context, state) => const MainNavigationShell(),
      ),
      GoRoute(
        path: '/ai-forge',
        builder: (context, state) => AiStudyForgeView(
          initialQuizId: state.uri.queryParameters['quizId'],
        ),
      ),
      GoRoute(
        path: '/study-tome',
        builder: (context, state) {
          final guide = state.extra;
          if (guide is StudyGuide) {
            return StudyGuideViewerView(guide: guide);
          }
          return const AiStudyForgeView();
        },
      ),
    ],
  );
});
