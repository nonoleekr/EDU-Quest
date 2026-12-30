import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/eduquest_app.dart';
import 'data/local/demo_store.dart';
import 'data/local/hive_boxes.dart';
import 'data/repositories/question_repository.dart';
import 'data/repositories/study_guide_repository.dart';
import 'providers/repository_providers.dart';

const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await HiveBoxes.init();
    await QuestionRepository().seedIfEmpty();

    var supabaseReady = false;
    if (_supabaseUrl.isNotEmpty && _supabaseAnonKey.isNotEmpty) {
      await Supabase.initialize(
        url: _supabaseUrl,
        publishableKey: _supabaseAnonKey,
      );
      supabaseReady = true;
    }

    final demoStore = supabaseReady ? null : await HiveDemoStore.open();
    final studyGuideStore = await HiveStudyGuideStore.open();

    runApp(
      ProviderScope(
        overrides: [
          isSupabaseConfiguredProvider.overrideWithValue(supabaseReady),
          demoStoreProvider.overrideWithValue(demoStore),
          studyGuideStoreProvider.overrideWithValue(studyGuideStore),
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
