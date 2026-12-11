import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/preferences_provider.dart';
import '../theme/pixel_theme.dart';
import 'router.dart';

/// Root widget of the EduQuest application using role-based `go_router` and
/// the 16-bit Pixel RPG Daylight Scroll (light) / Dungeon Night (dark) themes.
class EduQuestApp extends ConsumerWidget {
  const EduQuestApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp.router(
      title: 'EduQuest',
      debugShowCheckedModeBanner: false,
      theme: PixelTheme.light(),
      darkTheme: PixelTheme.dark(),
      themeMode: themeMode,
      routerConfig: router,
    );
  }
}
