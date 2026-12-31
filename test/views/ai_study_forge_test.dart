import 'package:eduquest/app/eduquest_app.dart';
import 'package:eduquest/data/repositories/auth_repository.dart';
import 'package:eduquest/data/repositories/quiz_repository.dart';
import 'package:eduquest/data/repositories/study_guide_repository.dart';
import 'package:eduquest/models/question.dart';
import 'package:eduquest/models/study_guide.dart';
import 'package:eduquest/providers/ai_providers.dart';
import 'package:eduquest/providers/auth_provider.dart';
import 'package:eduquest/providers/preferences_provider.dart';
import 'package:eduquest/providers/repository_providers.dart';
import 'package:eduquest/services/ai/ai_key_vault.dart';
import 'package:eduquest/services/ai/ai_provider_adapter.dart';
import 'package:eduquest/theme/pixel_theme.dart';
import 'package:eduquest/views/ai/ai_settings_dialog.dart';
import 'package:eduquest/views/ai/ai_study_forge_view.dart';
import 'package:eduquest/views/ai/study_guide_viewer_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../fakes/fake_ai_provider_adapter.dart';
import '../fakes/fake_repositories.dart';

const _longStudyNotes =
    'Photosynthesis converts light energy into chemical energy inside chloroplasts. '
    'Chlorophyll pigments absorb red and blue wavelengths while reflecting green light. '
    'During the light-dependent reactions in the thylakoid membrane, water molecules split '
    'to release oxygen gas and generate ATP and NADPH for the Calvin cycle.';

Future<({
  ProviderContainer container,
  LocalAuthRepository authRepo,
  LocalQuizRepository quizRepo,
  LocalStudyGuideRepository guideRepo,
})> _pumpForgeApp(
  WidgetTester tester, {
  required Widget home,
  FakeAiProviderAdapter? fakeAdapter,
  bool isCloudMode = true,
  bool isWebVault = false,
  http.Client? httpClient,
  ThemeMode themeMode = ThemeMode.light,
  Size viewport = const Size(1280, 800),
  String? signInEmail,
}) async {
  tester.view.physicalSize = viewport;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final authRepo = LocalAuthRepository();
  final guideRepo = LocalStudyGuideRepository();
  final quizRepo = LocalQuizRepository(
    authRepository: authRepo,
    studyGuideRepository: guideRepo,
  );
  final vault = AiKeyVault(
    isWeb: isWebVault,
    nativeBackend: MemorySecretBackend(),
    webPersistentBackend: MemorySecretBackend(),
  );

  final container = ProviderContainer(
    overrides: [
      isSupabaseConfiguredProvider.overrideWithValue(isCloudMode),
      questionRepositoryProvider.overrideWithValue(FakeQuestionRepository()),
      attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
      profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
      authRepositoryProvider.overrideWithValue(authRepo),
      quizRepositoryProvider.overrideWithValue(quizRepo),
      localStudyGuideRepositoryProvider.overrideWithValue(guideRepo),
      studyGuideRepositoryProvider.overrideWithValue(guideRepo),
      aiKeyVaultProvider.overrideWithValue(vault),
      if (httpClient != null) aiHttpClientProvider.overrideWithValue(httpClient),
      if (fakeAdapter != null) freePlanAdapterProvider.overrideWithValue(fakeAdapter),
      aiQuotaStatusProvider.overrideWith(
        (ref) async => const AiQuotaStatus(
          freePlanEnabled: true,
          perUserDailyLimit: 3,
          usedToday: 1,
          remainingToday: 2,
          maxInputChars: 15000,
          globalAvailable: true,
        ),
      ),
    ],
  );
  addTearDown(container.dispose);

  container.read(themeModeProvider.notifier).state = themeMode;
  if (signInEmail != null) {
    await container.read(authProvider.notifier).signIn(
          email: signInEmail,
          password: 'password123',
        );
  }

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: PixelTheme.light(),
        darkTheme: PixelTheme.dark(),
        themeMode: themeMode,
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();

  return (
    container: container,
    authRepo: authRepo,
    quizRepo: quizRepo,
    guideRepo: guideRepo,
  );
}

void main() {
  testWidgets('Teacher forges study pack via Pre-Send Preview and saves to quiz + published tome',
      (tester) async {
    final fakeAdapter = FakeAiProviderAdapter(
      providerMode: StudyProviderMode.freePlan,
      displayName: 'EduQuest Free Plan',
    );
    final env = await _pumpForgeApp(
      tester,
      home: const AiStudyForgeView(initialQuizId: 'quiz-sample-101'),
      fakeAdapter: fakeAdapter,
      signInEmail: 'teacher@eduquest.demo',
    );

    expect(find.text('FREE PLAN · 2/3 LEFT'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('forge_source_field')), _longStudyNotes);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('forge_generate_button')));
    await tester.tap(find.byKey(const Key('forge_generate_button')));
    await tester.pumpAndSettle();

    // Pre-Send Preview dialog gates any AI call.
    expect(find.text('Pre-Send Preview'), findsOneWidget);
    expect(fakeAdapter.recordedRequests, isEmpty);

    await tester.tap(find.byKey(const Key('presend_confirm_button')));
    await tester.pumpAndSettle();

    expect(fakeAdapter.recordedRequests, hasLength(1));
    expect(find.text('Review Study Pack'), findsOneWidget);
    expect(find.text('Core Concept'), findsOneWidget);
    expect(find.textContaining('Verbatim quote from the source.'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('draft_save_teacher_button')));
    await tester.tap(find.byKey(const Key('draft_save_teacher_button')));
    await tester.pumpAndSettle();

    final savedGuide = await env.guideRepo.getGuideForQuiz('quiz-sample-101', publishedOnly: true);
    expect(savedGuide, isNotNull);
    expect(savedGuide!.title, 'Sample Grounded Study Pack');
    expect(savedGuide.isPublished, isTrue);
    expect(savedGuide.isLocalOnly, isFalse);

    final questions = await env.quizRepo.getQuizQuestions('quiz-sample-101');
    expect(questions.length, 4); // 3 seeded + 1 forged
  });

  testWidgets('NotebookLM zero-cost import parses fenced JSON and displays parser warnings',
      (tester) async {
    await _pumpForgeApp(
      tester,
      home: const AiStudyForgeView(),
      isCloudMode: false,
      signInEmail: 'teacher@eduquest.demo',
    );

    await tester.tap(find.byKey(const Key('forge_tab_notebooklm')));
    await tester.pumpAndSettle();

    const fencedPayload = '''
Here is your study pack from NotebookLM:
```json
{
  "title": "Chloroplast Essentials",
  "summary": "Chloroplasts drive photosynthesis in plant cells.",
  "notes": [
    {
      "heading": "Thylakoid Membrane",
      "body": "Hosts the light-dependent reactions.",
      "sourceQuote": "water molecules split to release oxygen gas"
    }
  ],
  "questions": [
    {
      "text": "Where do light-dependent reactions occur?",
      "options": ["Thylakoid membrane", "Nucleus", "Ribosome", "Cell wall"],
      "correctIndex": 0,
      "explanation": "Thylakoid membranes house photosystems."
    },
    {
      "text": "Broken question with too few options?",
      "options": ["Only one"],
      "correctIndex": 0
    }
  ]
}
```
''';

    await tester.enterText(find.byKey(const Key('nlm_paste_field')), fencedPayload);
    await tester.ensureVisible(find.byKey(const Key('nlm_parse_button')));
    await tester.tap(find.byKey(const Key('nlm_parse_button')));
    await tester.pumpAndSettle();

    expect(find.text('Review Study Pack'), findsOneWidget);
    expect(find.textContaining('Parser Notices'), findsOneWidget);
    expect(find.text('Thylakoid Membrane'), findsOneWidget);
    expect(find.textContaining('Where do light-dependent reactions occur?'), findsOneWidget);
  });

  testWidgets('Quota exhausted fails closed without switching aiModeProvider', (tester) async {
    final fakeAdapter = FakeAiProviderAdapter(
      providerMode: StudyProviderMode.freePlan,
      displayName: 'EduQuest Free Plan',
      nextError: const AiGenerationException(
        code: AiErrorCode.quotaExhausted,
        message: 'Daily Free Plan limit reached. Try again tomorrow or switch to BYOK.',
        canSwitchToByok: true,
        statusCode: 429,
      ),
    );
    final env = await _pumpForgeApp(
      tester,
      home: const AiStudyForgeView(),
      fakeAdapter: fakeAdapter,
      signInEmail: 'student@eduquest.demo',
    );

    expect(env.container.read(aiModeProvider), AiMode.freePlan);

    await tester.enterText(find.byKey(const Key('forge_source_field')), _longStudyNotes);
    await tester.ensureVisible(find.byKey(const Key('forge_generate_button')));
    await tester.tap(find.byKey(const Key('forge_generate_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('presend_confirm_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('forge_error_banner')), findsOneWidget);
    expect(find.byKey(const Key('forge_error_byok_button')), findsOneWidget);
    expect(find.byKey(const Key('forge_error_notebooklm_button')), findsOneWidget);
    // Fail-closed guarantee: billing mode must NOT silently switch.
    expect(env.container.read(aiModeProvider), AiMode.freePlan);
  });

  testWidgets('Student saves local-only solo Study Tome and launches isolated Solo Practice',
      (tester) async {
    var practiceLaunched = false;
    final fakeAdapter = FakeAiProviderAdapter(
      providerMode: StudyProviderMode.freePlan,
      displayName: 'EduQuest Free Plan',
    );
    final env = await _pumpForgeApp(
      tester,
      home: AiStudyForgeView(
        onStartSoloPractice: () => practiceLaunched = true,
      ),
      fakeAdapter: fakeAdapter,
      signInEmail: 'student@eduquest.demo',
    );

    await tester.enterText(find.byKey(const Key('forge_source_field')), _longStudyNotes);
    await tester.ensureVisible(find.byKey(const Key('forge_generate_button')));
    await tester.tap(find.byKey(const Key('forge_generate_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('presend_confirm_button')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('draft_save_and_practice_button')));
    await tester.tap(find.byKey(const Key('draft_save_and_practice_button')));
    await tester.pumpAndSettle();

    expect(practiceLaunched, isTrue);
    final guides = await env.guideRepo.getGuidesForOwner('student-demo-1');
    expect(guides, hasLength(1));
    expect(guides.first.isLocalOnly, isTrue);
    expect(guides.first.isPublished, isFalse);
    expect(guides.first.practiceQuestions, hasLength(1));
  });

  testWidgets('Student joining EDU101 with published Study Tome reads it before starting quiz',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final authRepo = LocalAuthRepository();
    final guideRepo = LocalStudyGuideRepository();
    final quizRepo = LocalQuizRepository(
      authRepository: authRepo,
      studyGuideRepository: guideRepo,
    );

    final now = DateTime(2026, 12, 31);
    await guideRepo.saveGuide(
      StudyGuide(
        id: 'guide-edu101',
        ownerId: 'teacher-demo-1',
        quizId: 'quiz-sample-101',
        title: 'Python Basics Study Tome',
        sourceLabel: 'Week 1 Slides',
        summaryMd: 'Review Python file extensions, function syntax, and FIFO queues.',
        notes: const [
          StudyNote(
            heading: 'Queues vs Stacks',
            body: 'Queues follow FIFO while stacks follow LIFO.',
            sourceQuote: 'A queue processes elements in the order they were added.',
          ),
        ],
        providerMode: StudyProviderMode.notebooklmImport,
        isPublished: true,
        createdAt: now,
        updatedAt: now,
      ),
    );

    final container = ProviderContainer(
      overrides: [
        isSupabaseConfiguredProvider.overrideWithValue(false),
        questionRepositoryProvider.overrideWithValue(FakeQuestionRepository()),
        attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
        profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
        authRepositoryProvider.overrideWithValue(authRepo),
        quizRepositoryProvider.overrideWithValue(quizRepo),
        localStudyGuideRepositoryProvider.overrideWithValue(guideRepo),
        studyGuideRepositoryProvider.overrideWithValue(guideRepo),
      ],
    );
    addTearDown(container.dispose);

    await container.read(authProvider.notifier).signIn(
          email: 'student@eduquest.demo',
          password: 'password123',
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const EduQuestApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'EDU101');
    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('briefing_read_tome_button')), findsOneWidget);
    await tester.tap(find.byKey(const Key('briefing_read_tome_button')));
    await tester.pumpAndSettle();

    expect(find.text('Python Basics Study Tome'), findsOneWidget);
    expect(find.text('Queues vs Stacks'), findsOneWidget);
    expect(
      find.textContaining('A queue processes elements in the order they were added.'),
      findsOneWidget,
    );
    // Answer keys must not appear on the Study Tome reader.
    expect(find.text('Correct answer:'), findsNothing);
  });

  testWidgets('AI Settings shows Web XSS warning, verifies/saves BYOK key, and clears it',
      (tester) async {
    final mockHttp = MockClient((request) async {
      return http.Response('{"models":[]}', 200);
    });

    final env = await _pumpForgeApp(
      tester,
      home: const Scaffold(body: AiSettingsDialog()),
      isWebVault: true,
      httpClient: mockHttp,
      signInEmail: 'teacher@eduquest.demo',
    );

    await tester.tap(find.byKey(const Key('ai_mode_byok_gemini')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('web_xss_warning_banner')), findsOneWidget);
    expect(find.byKey(const Key('remember_on_web_checkbox')), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('byok_api_key_field')),
      'AIzaSyFakeTestKey123456',
    );
    await tester.ensureVisible(find.byKey(const Key('verify_save_key_button')));
    await tester.tap(find.byKey(const Key('verify_save_key_button')));
    await tester.pumpAndSettle();

    expect(find.text('Key verified and saved locally on this device.'), findsOneWidget);
    expect(env.container.read(aiModeProvider), AiMode.byokGemini);
    expect(env.container.read(byokConfigProvider).valueOrNull?.hasKey, isTrue);

    await tester.ensureVisible(find.byKey(const Key('clear_api_key_button')));
    await tester.tap(find.byKey(const Key('clear_api_key_button')));
    await tester.pumpAndSettle();

    expect(find.text('Saved API key cleared from this device.'), findsOneWidget);
    expect(env.container.read(byokConfigProvider).valueOrNull, isNull);
  });

  for (final viewport in const [Size(1280, 800), Size(390, 844)]) {
    for (final themeMode in const [ThemeMode.light, ThemeMode.dark]) {
      testWidgets(
          'AI Forge and Study Tome render cleanly at ${viewport.width.toInt()}x${viewport.height.toInt()} (${themeMode.name})',
          (tester) async {
        await _pumpForgeApp(
          tester,
          home: const AiStudyForgeView(),
          fakeAdapter: FakeAiProviderAdapter(),
          themeMode: themeMode,
          viewport: viewport,
          signInEmail: 'student@eduquest.demo',
        );
        expect(tester.takeException(), isNull);

        final sampleGuide = StudyGuide(
          id: 'g-resp',
          ownerId: 'student-demo-1',
          title: 'Responsive Tome',
          sourceLabel: 'Notes.md',
          summaryMd: 'Clean layout across desktop and phone viewports.',
          notes: const [
            StudyNote(
              heading: 'Layout Discipline',
              body: 'Cards stack cleanly on narrow phones.',
              sourceQuote: 'Zero RenderFlex overflows.',
            ),
          ],
          citations: const [
            StudyCitation(label: 'Notes.md', quote: 'Zero RenderFlex overflows.'),
          ],
          isLocalOnly: true,
          practiceQuestions: [
            Question(
              id: 'q-1',
              category: 'Study',
              text: 'Sample solo question?',
              options: const ['A', 'B', 'C', 'D'],
              correctIndex: 0,
              explanation: 'Sample explanation.',
            ),
          ],
          createdAt: DateTime(2026, 12, 31),
          updatedAt: DateTime(2026, 12, 31),
        );

        await _pumpForgeApp(
          tester,
          home: StudyGuideViewerView(
            guide: sampleGuide,
            onStartSoloPractice: () {},
          ),
          themeMode: themeMode,
          viewport: viewport,
          signInEmail: 'student@eduquest.demo',
        );
        expect(find.byKey(const Key('tome_start_practice_button')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
