import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// App-wide visual mode — defaults to Daylight Scroll (Light).
final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.light);

/// Optional 8-bit chiptune SFX toggle — enabled by default with a mute
/// toggle in the AppBar.
final sfxEnabledProvider = StateProvider<bool>((ref) => true);
