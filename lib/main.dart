import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/eduquest_app.dart';
import 'data/local/demo_store.dart';
import 'data/local/hive_boxes.dart';
import 'data/repositories/daily_quest_repository.dart';
import 'data/repositories/question_repository.dart';
import 'data/repositories/study_guide_repository.dart';
import 'providers/daily_quest_providers.dart';
import 'providers/repository_providers.dart';
import 'services/discord/discord_activity_bridge.dart';

const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await HiveBoxes.init();
    await QuestionRepository().seedIfEmpty();

    final discordContext = DiscordActivityBridge.detect();
    final effectiveSupabaseUrl = DiscordActivityBridge.resolveSupabaseUrl(
      _supabaseUrl,
      discordContext,
    );

    var supabaseReady = false;
    if (effectiveSupabaseUrl.isNotEmpty && _supabaseAnonKey.isNotEmpty) {
      await Supabase.initialize(
        url: effectiveSupabaseUrl,
        publishableKey: _supabaseAnonKey,
      );
      supabaseReady = true;
    }

    final demoStore = supabaseReady ? null : await HiveDemoStore.open();
    final studyGuideStore = await HiveStudyGuideStore.open();
    final dailyQuestStore = await HiveDailyQuestStore.open();

    runApp(
      ProviderScope(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(supabaseReady),
          demoStoreProvider.overrideWithValue(demoStore),
          studyGuideStoreProvider.overrideWithValue(studyGuideStore),
          dailyQuestStoreProvider.overrideWithValue(dailyQuestStore),
          discordActivityContextProvider.overrideWithValue(discordContext),
        ],
        child: const EduQuestApp(),
      ),
    );
  } catch (error) {
    runApp(_StartupErrorApp(error: error));
  }
}

/// Shown if local storage fails to initialize (e.g. corrupted data on disk)
/// so the user sees an explanation instead of a blank screen.
class _StartupErrorApp extends StatelessWidget {
  const _StartupErrorApp({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.error_outline, color: Colors.red, size: 64),
                const SizedBox(height: 16),
                const Text(
                  'EduQuest couldn\'t start',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  'Something went wrong loading your saved data:\n$error',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.grey),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
