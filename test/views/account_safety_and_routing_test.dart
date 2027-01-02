import 'dart:async';
import 'dart:convert';

import 'package:eduquest/app/eduquest_app.dart';
import 'package:eduquest/app/router.dart';
import 'package:eduquest/data/local/user_scope.dart';
import 'package:eduquest/data/repositories/auth_repository.dart';
import 'package:eduquest/data/repositories/daily_quest_repository.dart';
import 'package:eduquest/data/repositories/live_room_repository.dart';
import 'package:eduquest/data/repositories/quiz_repository.dart';
import 'package:eduquest/models/app_user.dart';
import 'package:eduquest/models/question.dart';
import 'package:eduquest/providers/auth_provider.dart';
import 'package:eduquest/providers/daily_quest_providers.dart';
import 'package:eduquest/providers/live_room_providers.dart';
import 'package:eduquest/providers/profile_provider.dart';
import 'package:eduquest/providers/repository_providers.dart';
import 'package:eduquest/services/browser_leave_guard.dart';
import 'package:eduquest/views/game_night/game_night_hub_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;

import '../fakes/fake_repositories.dart';

const _studentAId = '00000000-0000-0000-0000-00000000000a';
const _studentBId = '00000000-0000-0000-0000-00000000000b';
const _anonId = '00000000-0000-0000-0000-000000000099';

String _jwtFor(String userId) {
  String part(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  final exp = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
  return '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': userId, 'exp': exp})}.sig';
}

Map<String, dynamic> _sessionPayload({
  required String id,
  required String email,
  required String name,
  bool isAnonymous = false,
}) =>
    {
      'access_token': _jwtFor(id),
      'token_type': 'bearer',
      'expires_in': 3600,
      'refresh_token': 'refresh-$id',
      'user': {
        'id': id,
        'aud': 'authenticated',
        'email': isAnonymous ? '' : email,
        'is_anonymous': isAnonymous,
        'app_metadata': isAnonymous ? {'provider': 'anonymous'} : <String, dynamic>{},
        'user_metadata': {'display_name': name, 'role': 'student'},
        'created_at': '2026-12-01T00:00:00Z',
      },
    };

class _StandInSupabase {
  final List<http.Request> requests = [];
  bool profilesDown = false;
  Completer<void>? profileGate;
  final Map<String, Completer<void>> profileGateById = {};
  final Set<String> failProfileIds = {};

  final Map<String, Map<String, dynamic>> profilesById = {
    _studentAId: {
      'id': _studentAId,
      'display_name': 'Student A',
      'role': 'student',
      'xp': 120,
      'streak': 3,
      'high_score_percent': 90,
    },
    _studentBId: {
      'id': _studentBId,
      'display_name': 'Student B',
      'role': 'student',
      'xp': 20,
      'streak': 1,
      'high_score_percent': 50,
    },
  };

  String _activeTokenSub(http.Request request) {
    final authHeader = request.headers['Authorization'] ?? request.headers['authorization'] ?? '';
    final token = authHeader.replaceFirst('Bearer ', '').trim();
    final parts = token.split('.');
    if (parts.length < 2) return '';
    try {
      final normalized = base64Url.normalize(parts[1]);
      final payload = jsonDecode(utf8.decode(base64Url.decode(normalized))) as Map;
      return (payload['sub'] as String?) ?? '';
    } catch (_) {
      return '';
    }
  }

  SupabaseClient createClient() => SupabaseClient(
        'http://localhost',
        'test-key',
        authOptions: const AuthClientOptions(
          autoRefreshToken: false,
          authFlowType: AuthFlowType.implicit,
        ),
        httpClient: MockClient((request) async {
          requests.add(request);
          final path = request.url.path;
          Object? body = [];
          var status = 200;

          if (path == '/auth/v1/token') {
            final reqBody = jsonDecode(request.body) as Map;
            final email = (reqBody['email'] as String?) ?? '';
            if (email.contains('studentb')) {
              body = _sessionPayload(
                id: _studentBId,
                email: 'studentb@example.com',
                name: 'Student B',
              );
            } else {
              body = _sessionPayload(
                id: _studentAId,
                email: 'studenta@example.com',
                name: 'Student A',
              );
            }
          } else if (path == '/auth/v1/signup') {
            final reqBody = jsonDecode(request.body) as Map;
            final isAnon = ((reqBody['email'] as String?) ?? '').isEmpty;
            if (isAnon) {
              body = _sessionPayload(
                id: _anonId,
                email: '',
                name: 'PartyGuest',
                isAnonymous: true,
              );
            } else {
              body = _sessionPayload(
                id: _studentAId,
                email: reqBody['email'] as String,
                name: 'Student A',
              );
            }
          } else if (path == '/auth/v1/logout') {
            status = 204;
            return http.Response('', status, request: request);
          } else if (path == '/rest/v1/profiles') {
            final idFilter = request.url.queryParameters['id'] ?? '';
            final id = idFilter.replaceFirst('eq.', '');
            final gate = profileGateById[id] ?? profileGate;
            if (gate != null && !gate.isCompleted) {
              await gate.future;
            }
            if (profilesDown || failProfileIds.contains(id)) {
              status = 503;
              body = {'message': 'Network unavailable'};
            } else {
              body = profilesById[id] ?? profilesById[_studentAId];
            }
          } else if (path == '/rest/v1/rpc/get_daily_quest') {
            body = {
              'quest_date': '2026-12-31',
              'quest_number': 9001,
              'title': 'Cloud Test Quest',
              'questions': [
                {
                  'id': 'cloud-1',
                  'category': 'Test',
                  'stage': 'warmup',
                  'text': 'Cloud Q1?',
                  'options': ['4', '3', '5', '6'],
                  'time_limit_sec': 20,
                  'multiplier': 1,
                },
              ],
            };
          } else if (path == '/rest/v1/rpc/submit_daily_attempt') {
            body = {
              'result_tiles': 'G',
              'correct': 1,
              'total': 1,
              'score': 1500,
              'reviews': [
                {'question_id': 'cloud-1', 'correct_index': 0, 'explanation': '2+2=4'},
              ],
            };
          }

          return http.Response(
            jsonEncode(body),
            status,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );

  List<String> rpcRequestSubjects(String rpcName) => [
        for (final r in requests.where((r) => r.url.path == '/rest/v1/rpc/$rpcName'))
          _activeTokenSub(r),
      ];
}

class _CrossTabAuthRepository implements AuthRepository {
  _CrossTabAuthRepository(this._user);

  AppUser? _user;
  final StreamController<AppUser?> _controller = StreamController<AppUser?>.broadcast();
  bool canceled = false;

  void emitExternalSignOut() {
    _user = null;
    _controller.add(null);
  }

  void emitExternalSignIn(AppUser nextUser) {
    _user = nextUser;
    _controller.add(nextUser);
  }

  @override
  AppUser? get currentUser => _user;

  @override
  bool get hasPendingSession => false;

  @override
  Future<AppUser?> restoreSession() async => _user;

  @override
  Stream<AppUser?> authStateChanges() {
    late final StreamController<AppUser?> proxy;
    StreamSubscription<AppUser?>? sub;
    proxy = StreamController<AppUser?>(
      onListen: () {
        sub = _controller.stream.listen(proxy.add);
      },
      onCancel: () async {
        canceled = true;
        await sub?.cancel();
      },
    );
    return proxy.stream;
  }

  @override
  Future<AppUser> continueAsGuestStudent() async => const AppUser(
        id: 'guest-student',
        email: 'guest@local',
        displayName: 'Player',
        role: UserRole.student,
        isGuest: true,
      );

  @override
  Future<void> signInWithGoogle() async {}

  @override
  List<AppUser> getAllUsersSync() => _user != null ? [_user!] : const [];

  @override
  Future<AppUser> signIn({required String email, required String password}) async => _user!;

  @override
  Future<void> signOut() async {
    _user = null;
    _controller.add(null);
  }

  @override
  Future<AppUser> signUp({
    required String email,
    required String password,
    required String displayName,
    required UserRole role,
  }) async =>
      _user!;

  @override
  Future<AppUser?> updateProfileStats({
    required int xp,
    required int streak,
    DateTime? lastActiveDate,
    required double highScorePercent,
  }) async =>
      _user;
}

List<Question> _localBank() => [
      for (var i = 0; i < 6; i++)
        Question(
          id: 'local-$i',
          category: 'Computing Basics',
          text: 'Local Q$i?',
          options: const ['A', 'B', 'C', 'D'],
          correctIndex: 0,
          explanation: 'Local',
        ),
    ];

void main() {
  group('Part 1: Account & session safety', () {
    testWidgets(
        'saved Supabase session shows loading state without flashing sign-in, then restores Student A name, XP and streak',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final server = _StandInSupabase();
      final client = server.createClient();
      // Sign in as Student A (simulates a saved Supabase session surviving reload).
      await client.auth.signInWithPassword(
        email: 'studenta@example.com',
        password: 'password123',
      );

      // Gate the profile lookup so we can verify the loading screen renders first.
      server.profileGate = Completer<void>();

      // Fresh repository + container simulates a full app restart with saved session.
      final freshRepo = SupabaseAuthRepository(client);
      expect(freshRepo.hasPendingSession, isTrue);

      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(true),
          authRepositoryProvider.overrideWithValue(freshRepo),
          questionRepositoryProvider.overrideWithValue(FakeQuestionRepository()..seedWith(_localBank())),
          attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
          quizRepositoryProvider.overrideWithValue(LocalQuizRepository()),
          dailyQuestStoreProvider.overrideWithValue(FakeDemoStore()),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const EduQuestApp(),
        ),
      );
      await tester.pump();

      // Loading screen appears while checking — sign-in page does NOT flash.
      expect(find.byKey(const Key('session_restoring_screen')), findsOneWidget);
      expect(find.text('Welcome back, Student A!'), findsNothing);
      expect(find.text('Sign In'), findsNothing);

      // Complete profile fetch -> Student A is restored with name, XP, and streak!
      server.profileGate!.complete();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('session_restoring_screen')), findsNothing);
      expect(find.text('Welcome back, Student A!'), findsOneWidget);
      expect(find.text('120 XP'), findsOneWidget);
      expect(find.text('3 Days'), findsOneWidget);
      expect(container.read(profileProvider).xp, 120);
      expect(container.read(profileProvider).streak, 3);
    });

    testWidgets(
        'if profile load fails while offline, keeps session and offers Retry without showing sign-in page',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final server = _StandInSupabase();
      final client = server.createClient();
      await client.auth.signInWithPassword(
        email: 'studenta@example.com',
        password: 'password123',
      );
      server.profilesDown = true;

      final freshRepo = SupabaseAuthRepository(client);
      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(true),
          authRepositoryProvider.overrideWithValue(freshRepo),
          questionRepositoryProvider.overrideWithValue(FakeQuestionRepository()..seedWith(_localBank())),
          attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
          quizRepositoryProvider.overrideWithValue(LocalQuizRepository()),
          dailyQuestStoreProvider.overrideWithValue(FakeDemoStore()),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const EduQuestApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Must show Retry screen — NOT sign-in page, and session stays alive.
      expect(find.byKey(const Key('session_restore_error_screen')), findsOneWidget);
      expect(find.byKey(const Key('session_restore_retry_button')), findsOneWidget);
      expect(client.auth.currentUser?.id, _studentAId);

      // Connection returns -> Retry loads Student A cleanly!
      server.profilesDown = false;
      await tester.tap(find.byKey(const Key('session_restore_retry_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('session_restore_error_screen')), findsNothing);
      expect(find.text('Welcome back, Student A!'), findsOneWidget);
    });

    test('guest never triggers cloud Daily Quest RPCs even when a Supabase session exists',
        () async {
      final server = _StandInSupabase();
      final client = server.createClient();
      await client.auth.signInWithPassword(
        email: 'studenta@example.com',
        password: 'password123',
      );
      server.requests.clear();

      final dailyRepo = DailyQuestRepository(
        questionRepository: FakeQuestionRepository()..seedWith(_localBank()),
        store: FakeDemoStore(),
        supabaseClient: client,
      );

      // signedInUserId is null (guest) -> must NEVER call get_daily_quest!
      final guestBundle = await dailyRepo.loadQuest(
        now: DateTime.utc(2026, 12, 31, 6, 0),
        scopeId: UserScope.guestScopeId,
        signedInUserId: null,
      );
      expect(guestBundle.quest.isCloud, isFalse);
      expect(server.rpcRequestSubjects('get_daily_quest'), isEmpty);

      // Submitting guest local quest must NEVER call submit_daily_attempt!
      await dailyRepo.submitAttempt(
        quest: guestBundle.quest,
        selectedIndexes: List<int?>.filled(guestBundle.quest.questions.length, 0),
        perQuestionMs: List<int>.filled(guestBundle.quest.questions.length, 2000),
        scopeId: UserScope.guestScopeId,
        signedInUserId: null,
      );
      expect(server.rpcRequestSubjects('submit_daily_attempt'), isEmpty);
    });

    test(
        'cloud Daily Quest stops with DailyQuestAccountMismatchException if user changes before submit and neither submits nor grades locally',
        () async {
      final server = _StandInSupabase();
      final client = server.createClient();
      await client.auth.signInWithPassword(
        email: 'studenta@example.com',
        password: 'password123',
      );

      final dailyRepo = DailyQuestRepository(
        questionRepository: FakeQuestionRepository()..seedWith(_localBank()),
        store: FakeDemoStore(),
        supabaseClient: client,
      );

      final bundle = await dailyRepo.loadQuest(
        now: DateTime.utc(2026, 12, 31, 6, 0),
        scopeId: _studentAId,
        signedInUserId: _studentAId,
      );
      expect(bundle.quest.isCloud, isTrue);
      expect(server.rpcRequestSubjects('get_daily_quest'), [_studentAId]);

      // Mid-quest, session switches to Student B!
      await client.auth.signOut();
      await client.auth.signInWithPassword(
        email: 'studentb@example.com',
        password: 'password123',
      );
      server.requests.clear();

      await expectLater(
        dailyRepo.submitAttempt(
          quest: bundle.quest,
          selectedIndexes: const [0],
          perQuestionMs: const [2000],
          scopeId: _studentAId,
          signedInUserId: _studentBId,
          startedByUserId: _studentAId,
        ),
        throwsA(isA<DailyQuestAccountMismatchException>()),
      );

      // Must NOT submit to server AND must NOT save a locally graded result!
      expect(server.rpcRequestSubjects('submit_daily_attempt'), isEmpty);
      expect(dailyRepo.getSavedResult('2026-12-31', scopeId: _studentAId), isNull);
    });

    test('after A signs out, refresh stays signed out; when B signs in, requests use B id',
        () async {
      final server = _StandInSupabase();
      final client = server.createClient();
      final repoA = SupabaseAuthRepository(client);
      final authA = AuthController(repoA);
      addTearDown(authA.dispose);

      await authA.signIn(email: 'studenta@example.com', password: 'password123');
      expect(authA.state.user?.id, _studentAId);

      // A signs out -> simulated reload starts signed out with no pending session.
      await authA.signOut();
      final afterSignOutRepo = SupabaseAuthRepository(client);
      expect(afterSignOutRepo.hasPendingSession, isFalse);
      expect(await afterSignOutRepo.restoreSession(), isNull);

      // B signs in -> every Daily Quest RPC uses B's JWT/id.
      final authB = AuthController(afterSignOutRepo);
      addTearDown(authB.dispose);
      await authB.signIn(email: 'studentb@example.com', password: 'password123');
      expect(authB.state.user?.id, _studentBId);

      server.requests.clear();
      final dailyRepo = DailyQuestRepository(
        questionRepository: FakeQuestionRepository()..seedWith(_localBank()),
        store: FakeDemoStore(),
        supabaseClient: client,
      );
      final bundleB = await dailyRepo.loadQuest(
        now: DateTime.utc(2026, 12, 31, 6, 0),
        scopeId: _studentBId,
        signedInUserId: _studentBId,
      );
      expect(bundleB.quest.isCloud, isTrue);
      await dailyRepo.submitAttempt(
        quest: bundleB.quest,
        selectedIndexes: const [0],
        perQuestionMs: const [2000],
        scopeId: _studentBId,
        signedInUserId: _studentBId,
        startedByUserId: _studentBId,
      );
      expect(server.rpcRequestSubjects('get_daily_quest'), [_studentBId]);
      expect(server.rpcRequestSubjects('submit_daily_attempt'), [_studentBId]);
    });

    test('sign-out in one tab updates another tab and listener cancels on dispose', () async {
      const studentA = AppUser(
        id: _studentAId,
        email: 'studenta@example.com',
        displayName: 'Student A',
        role: UserRole.student,
      );
      final repo = _CrossTabAuthRepository(studentA);
      final controller = AuthController(repo);

      expect(controller.state.user?.id, _studentAId);

      // Simulate sign-out broadcast from another browser tab.
      repo.emitExternalSignOut();
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.user, isNull);

      controller.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(repo.canceled, isTrue);
    });

    test(
        'Game Night guest may use an anonymous Supabase session (which never shows a signed-in student) and never reuses a named student session',
        () async {
      final server = _StandInSupabase();
      final client = server.createClient();

      // 1. Guest with no session -> signs in anonymously, returns anon ID.
      final anonIdentity = await GameNightHubView.resolvePlayerIdentity(
        rawDisplayName: 'GuestOne',
        appUser: null,
        isCloud: true,
        supabaseClient: client,
        nextLocalGuestId: () => 'local-guest',
      );
      expect(anonIdentity.userId, _anonId);

      // An anonymous session MUST NOT make the app show a signed-in student!
      final authRepo = SupabaseAuthRepository(client);
      expect(authRepo.hasPendingSession, isFalse);
      expect(await authRepo.restoreSession(), isNull);

      // 2. If a named student session exists in Supabase while appUser is null (guest),
      // Game Night MUST refuse to reuse the named student's session!
      await client.auth.signOut();
      await client.auth.signInWithPassword(
        email: 'studenta@example.com',
        password: 'password123',
      );
      await expectLater(
        GameNightHubView.resolvePlayerIdentity(
          rawDisplayName: 'GuestTwo',
          appUser: null,
          isCloud: true,
          supabaseClient: client,
          nextLocalGuestId: () => 'local-guest',
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('slow profile load for Student A is discarded when session switches to Student B',
        () async {
      final server = _StandInSupabase();
      final client = server.createClient();
      await client.auth.signInWithPassword(
        email: 'studenta@example.com',
        password: 'password123',
      );

      final gateA = Completer<void>();
      server.profileGateById[_studentAId] = gateA;

      final repo = SupabaseAuthRepository(client);
      final controller = AuthController(repo);
      addTearDown(controller.dispose);

      // Let restoreSession() reach the gated profile request for Student A.
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.isRestoringSession, isTrue);

      // While A's profile is still delayed, sign out A and sign in B.
      await client.auth.signOut();
      await client.auth.signInWithPassword(
        email: 'studentb@example.com',
        password: 'password123',
      );

      // Release A's stale profile response -> must show Student B, NEVER A!
      gateA.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(repo.currentUser?.id, _studentBId);
      expect(controller.state.user?.id, _studentBId);
      expect(controller.state.user?.displayName, 'Student B');
      expect(controller.state.sessionRestoreError, isNull);
    });

    test('slow profile load for Student A is discarded when session signs out', () async {
      final server = _StandInSupabase();
      final client = server.createClient();
      await client.auth.signInWithPassword(
        email: 'studenta@example.com',
        password: 'password123',
      );

      final gateA = Completer<void>();
      server.profileGateById[_studentAId] = gateA;

      final repo = SupabaseAuthRepository(client);
      final controller = AuthController(repo);
      addTearDown(controller.dispose);

      await Future<void>.delayed(Duration.zero);
      await client.auth.signOut();

      // Release A's stale profile response -> must stay signed out!
      gateA.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(repo.currentUser, isNull);
      expect(controller.state.user, isNull);
      expect(controller.state.sessionRestoreError, isNull);
    });

    test(
        'failed slow profile request for Student A does not show an error screen after switching to Student B or signing out',
        () async {
      // Case 1: A's profile fails while switched to B.
      final serverSwitch = _StandInSupabase();
      final clientSwitch = serverSwitch.createClient();
      await clientSwitch.auth.signInWithPassword(
        email: 'studenta@example.com',
        password: 'password123',
      );
      final gateSwitch = Completer<void>();
      serverSwitch.profileGateById[_studentAId] = gateSwitch;
      serverSwitch.failProfileIds.add(_studentAId);

      final repoSwitch = SupabaseAuthRepository(clientSwitch);
      final ctrlSwitch = AuthController(repoSwitch);
      addTearDown(ctrlSwitch.dispose);

      await Future<void>.delayed(Duration.zero);
      await clientSwitch.auth.signOut();
      await clientSwitch.auth.signInWithPassword(
        email: 'studentb@example.com',
        password: 'password123',
      );
      gateSwitch.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(ctrlSwitch.state.user?.id, _studentBId);
      expect(ctrlSwitch.state.sessionRestoreError, isNull);

      // Case 2: A's profile fails while signed out.
      final serverOut = _StandInSupabase();
      final clientOut = serverOut.createClient();
      await clientOut.auth.signInWithPassword(
        email: 'studenta@example.com',
        password: 'password123',
      );
      final gateOut = Completer<void>();
      serverOut.profileGateById[_studentAId] = gateOut;
      serverOut.failProfileIds.add(_studentAId);

      final repoOut = SupabaseAuthRepository(clientOut);
      final ctrlOut = AuthController(repoOut);
      addTearDown(ctrlOut.dispose);

      await Future<void>.delayed(Duration.zero);
      await clientOut.auth.signOut();
      gateOut.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(ctrlOut.state.user, isNull);
      expect(ctrlOut.state.sessionRestoreError, isNull);
    });
  });

  group('Part 2: go_router history, missing-data redirect, sign-out guard & quiz leave guard', () {
    testWidgets(
        'Game Night room returns to Game Night hub, missing refresh data redirects to home, and signing out blocks Back to previous student pages',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final authRepo = LocalAuthRepository();
      final quizRepo = LocalQuizRepository(authRepository: authRepo);
      final liveRepo = LocalLiveRoomRepository();
      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(FakeQuestionRepository()..seedWith(_localBank())),
          attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
          authRepositoryProvider.overrideWithValue(authRepo),
          quizRepositoryProvider.overrideWithValue(quizRepo),
          liveRoomRepositoryProvider.overrideWithValue(liveRepo),
          dailyQuestStoreProvider.overrideWithValue(FakeDemoStore()),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const EduQuestApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Sign in as Demo Student.
      await tester.tap(find.text('Demo Student'));
      await tester.pumpAndSettle();
      final router = container.read(routerProvider);
      expect(router.routeInformationProvider.value.uri.path, '/student');

      // Open Game Night via go_router from student dashboard.
      await tester.tap(find.byKey(const Key('student_game_night_button')));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/game-night');

      // Create room -> enters /game-night/room/:id.
      await tester.ensureVisible(find.byKey(const Key('gn_create_room_button')));
      await tester.tap(find.byKey(const Key('gn_create_room_button')));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, startsWith('/game-night/room/'));

      // Popping from Game Night room returns to /game-night hub (NOT skipping to /student!).
      router.pop();
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/game-night');

      // Popping from /game-night returns to /student.
      router.pop();
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/student');

      // Hard refresh on missing-extra routes redirects cleanly to /student (no error).
      router.go('/study-tome');
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/student');

      router.go('/game-night/room/missing-after-refresh');
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/student');

      // Sign out -> pressing/navigating back to /student or /ai-forge stays on /auth!
      await container.read(authProvider.notifier).signOut();
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/auth');

      router.go('/student');
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/auth');

      router.go('/ai-forge');
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/auth');
    });

    testWidgets('BrowserLeaveGuard arms during active quiz and disarms on exit or finish',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(() => BrowserLeaveGuard.setEnabled(false));

      final authRepo = LocalAuthRepository();
      final quizRepo = LocalQuizRepository(authRepository: authRepo);
      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(FakeQuestionRepository()..seedWith(_localBank())),
          attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
          authRepositoryProvider.overrideWithValue(authRepo),
          quizRepositoryProvider.overrideWithValue(quizRepo),
          dailyQuestStoreProvider.overrideWithValue(FakeDemoStore()),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const EduQuestApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Demo Student'));
      await tester.pumpAndSettle();
      expect(BrowserLeaveGuard.isEnabled, isFalse);

      // Start solo quiz -> leave guard arms immediately.
      await tester.tap(find.text('Start Quiz'));
      await tester.pumpAndSettle();
      expect(BrowserLeaveGuard.isEnabled, isTrue);

      // Exit quiz -> leave guard disarms immediately.
      await tester.tap(find.text('Exit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Leave Quiz'));
      await tester.pumpAndSettle();
      expect(BrowserLeaveGuard.isEnabled, isFalse);

      // Start EDU101 assigned quiz: briefing does NOT arm guard; Begin Quiz arms it;
      // finishing disarms it.
      await tester.enterText(find.byType(TextField).first, 'EDU101');
      await tester.tap(find.text('Join'));
      await tester.pumpAndSettle();
      expect(BrowserLeaveGuard.isEnabled, isFalse);

      await tester.tap(find.text('Begin Quiz'));
      await tester.pumpAndSettle();
      expect(BrowserLeaveGuard.isEnabled, isTrue);

      for (final (idx, answerText) in const ['.py', 'def', 'Queue'].indexed) {
        await tester.tap(find.text(answerText));
        await tester.pumpAndSettle();
        await tester.tap(find.text(idx == 2 ? 'Finish Quiz' : 'Next Question'));
        await tester.pumpAndSettle();
      }
      expect(BrowserLeaveGuard.isEnabled, isFalse);
    });

    testWidgets(
        'Teacher pages (Questions, Edit, Results, New Quiz) push via go_router, return to /teacher, and redirect to /teacher on missing refresh data',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final authRepo = LocalAuthRepository();
      final quizRepo = LocalQuizRepository(authRepository: authRepo);
      final container = ProviderContainer(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(false),
          questionRepositoryProvider.overrideWithValue(FakeQuestionRepository()..seedWith(_localBank())),
          attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
          authRepositoryProvider.overrideWithValue(authRepo),
          quizRepositoryProvider.overrideWithValue(quizRepo),
          dailyQuestStoreProvider.overrideWithValue(FakeDemoStore()),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const EduQuestApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Demo Teacher'));
      await tester.pumpAndSettle();
      final router = container.read(routerProvider);
      expect(router.routeInformationProvider.value.uri.path, '/teacher');

      // Open Questions -> pushes /teacher/quiz/questions -> pop returns to /teacher.
      await tester.tap(find.text('Questions').first);
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/teacher/quiz/questions');
      router.pop();
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/teacher');

      // Open Edit -> pushes /teacher/quiz/edit -> pop returns to /teacher.
      await tester.tap(find.text('Edit').first);
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/teacher/quiz/edit');
      router.pop();
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/teacher');

      // Open Results -> pushes /teacher/quiz/results -> pop returns to /teacher.
      await tester.tap(find.text('Results').first);
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/teacher/quiz/results');
      router.pop();
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/teacher');

      // Missing data after refresh on teacher sub-routes redirects cleanly to /teacher.
      for (final path in const [
        '/teacher/quiz/questions',
        '/teacher/quiz/edit',
        '/teacher/quiz/results',
      ]) {
        router.go(path);
        await tester.pumpAndSettle();
        expect(router.routeInformationProvider.value.uri.path, '/teacher');
      }
    });

    testWidgets(
        'extra-guarded route builders handle missing or wrong extra (browser Forward) by redirecting to home with no exception',
        (tester) async {
      const guardedPaths = [
        '/game-night/room/:roomId',
        '/teacher/quiz/questions',
        '/teacher/quiz/edit',
        '/teacher/quiz/results',
        '/study-tome',
      ];
      const badExtras = <Object?>[null, 'wrong-extra-type', 42];

      Future<void> verifyScenario({
        required AppUser? user,
        required String expectedHome,
      }) async {
        final authRepo = _CrossTabAuthRepository(user);
        final container = ProviderContainer(
          overrides: [
            isSupabaseConfiguredProvider.overrideWithValue(false),
            authRepositoryProvider.overrideWithValue(authRepo),
          ],
        );
        addTearDown(container.dispose);

        for (final path in guardedPaths) {
          for (final extra in badExtras) {
            final testRouter = GoRouter(
              initialLocation: '/test-forward',
              routes: [
                GoRoute(
                  path: '/test-forward',
                  builder: (_, _) => buildExtraGuardedRoute(path, extra),
                ),
                GoRoute(
                  path: '/auth',
                  builder: (_, _) => const Scaffold(body: Text('HOME:/auth')),
                ),
                GoRoute(
                  path: '/student',
                  builder: (_, _) => const Scaffold(body: Text('HOME:/student')),
                ),
                GoRoute(
                  path: '/teacher',
                  builder: (_, _) => const Scaffold(body: Text('HOME:/teacher')),
                ),
              ],
            );
            addTearDown(testRouter.dispose);

            await tester.pumpWidget(
              UncontrolledProviderScope(
                container: container,
                child: MaterialApp.router(routerConfig: testRouter),
              ),
            );
            await tester.pumpAndSettle();

            expect(
              tester.takeException(),
              isNull,
              reason: 'Route $path with extra=$extra threw an exception',
            );
            expect(
              find.text('HOME:$expectedHome'),
              findsOneWidget,
              reason: 'Route $path with extra=$extra should land on $expectedHome',
            );
          }
        }
      }

      await verifyScenario(
        user: const AppUser(
          id: _studentAId,
          email: 'studenta@example.com',
          displayName: 'Student A',
          role: UserRole.student,
        ),
        expectedHome: '/student',
      );
      await verifyScenario(
        user: const AppUser(
          id: 'teacher-1',
          email: 'teacher@example.com',
          displayName: 'Teacher',
          role: UserRole.teacher,
        ),
        expectedHome: '/teacher',
      );
      await verifyScenario(
        user: null,
        expectedHome: '/auth',
      );
    });
  });
}
