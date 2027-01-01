import 'package:eduquest/data/repositories/auth_repository.dart';
import 'package:eduquest/models/question.dart';
import 'package:eduquest/providers/daily_quest_providers.dart';
import 'package:eduquest/providers/repository_providers.dart';
import 'package:eduquest/theme/pixel_theme.dart';
import 'package:eduquest/views/daily/daily_quest_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import '../fakes/fake_repositories.dart';

void main() {
  late DateTime now;
  Future<ProviderContainer> make(WidgetTester t) async {
    t.view.physicalSize = const Size(1280, 1200); t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    now = DateTime.utc(2026, 12, 31, 6);
    final repo = FakeQuestionRepository()..seedWith([
      for (var i = 0; i < 8; i++) Question(id: 'q$i', category: 'Computing Basics', text: 'Q $i?',
        options: const ['w', 'x', 'y', 'z'], correctIndex: 0, explanation: 'e')]);
    final c = ProviderContainer(overrides: [
      isSupabaseConfiguredProvider.overrideWithValue(false),
      questionRepositoryProvider.overrideWithValue(repo),
      authRepositoryProvider.overrideWithValue(LocalAuthRepository()),
      dailyQuestStoreProvider.overrideWithValue(FakeDemoStore()),
      dailyQuestNowProvider.overrideWithValue(() => now)]);
    addTearDown(c.dispose);
    return c;
  }
  Widget app(ProviderContainer c, Widget home) => UncontrolledProviderScope(container: c, child: MaterialApp(theme: PixelTheme.light(), home: home));

  for (final drift in [0, 3]) {
    testWidgets('stage times out, timer tick late by $drift ms', (t) async {
      final c = await make(t);
      await t.pumpWidget(app(c, const DailyQuestView())); await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('daily_start_button'))); await t.pump();

      for (var i = 0; i < 100; i++) {
        now = now.add(Duration(milliseconds: 250 + drift));
        await t.pump(const Duration(milliseconds: 250));

      }

      expect(find.textContaining('TIME UP'), findsOneWidget);
    });
  }

  testWidgets('route popped without in-app dialog (browser Back), then reopened', (t) async {
    final c = await make(t);
    await t.pumpWidget(app(c, const DailyQuestView())); await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('daily_start_button'))); await t.pump();
    await t.tap(find.byKey(const Key('daily_option_0'))); await t.pump();
    await t.tap(find.byKey(const Key('daily_submit_button'))); await t.pump();
    await t.pumpWidget(app(c, const Text('home'))); await t.pump();
    await t.pumpWidget(app(c, const DailyQuestView())); await t.pumpAndSettle();

    expect(find.textContaining('Stage 2/5'), findsOneWidget);
  });
}
